#include "xcall_linphone_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <chrono>
#include <filesystem>
#include <memory>
#include <sstream>
#include <utility>

#include <bctoolbox/list.h>

namespace xcall_linphone {

namespace {

// The one plugin instance. Linphone C callbacks only receive the core
// pointer, so they route events through this. There is exactly one
// XcallLinphonePlugin per app run.
XcallLinphonePlugin *g_instance = nullptr;

std::string JsonEscape(const std::string &in) {
  std::string out;
  out.reserve(in.size() + 2);
  for (size_t i = 0; i < in.size(); ++i) {
    const char c = in[i];
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c >= 0 && c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out += c;
        }
        break;
    }
  }
  return out;
}

std::string RegStateName(int state) {
  switch (state) {
    case LinphoneRegistrationNone:
      return "none";
    case LinphoneRegistrationProgress:
      return "progress";
    case LinphoneRegistrationOk:
      return "ok";
    case LinphoneRegistrationCleared:
      return "cleared";
    case LinphoneRegistrationFailed:
      return "failed";
    default:
      return "unknown";
  }
}

std::string GetStringArg(const flutter::EncodableMap &args, const char *key,
                         const std::string &def) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return def;
  const std::string *v = std::get_if<std::string>(&it->second);
  return v != nullptr ? *v : def;
}

int GetIntArg(const flutter::EncodableMap &args, const char *key, int def) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return def;
  if (const int32_t *v = std::get_if<int32_t>(&it->second)) {
    return static_cast<int>(*v);
  }
  if (const int64_t *v = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*v);
  }
  return def;
}

bool GetBoolArg(const flutter::EncodableMap &args, const char *key, bool def) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return def;
  const bool *v = std::get_if<bool>(&it->second);
  return v != nullptr ? *v : def;
}

const flutter::EncodableMap *GetMapArgs(
    const flutter::MethodCall<flutter::EncodableValue> &call) {
  return std::get_if<flutter::EncodableMap>(call.arguments());
}

}  // namespace

// static
void XcallLinphonePlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *registrar) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "xcall_linphone",
          &flutter::StandardMethodCodec::GetInstance());

  auto plugin = std::make_unique<XcallLinphonePlugin>();

  channel->SetMethodCallHandler(
      [plugin_pointer = plugin.get()](const auto &call, auto result) {
        plugin_pointer->HandleMethodCall(call, std::move(result));
      });

  registrar->AddPlugin(std::move(plugin));
}

XcallLinphonePlugin::XcallLinphonePlugin() {
  g_instance = this;
  worker_running_ = true;
  worker_thread_ = std::thread([this] { WorkerLoop(); });
}

XcallLinphonePlugin::~XcallLinphonePlugin() {
  worker_running_ = false;
  cv_.notify_all();
  if (worker_thread_.joinable()) worker_thread_.join();
  if (g_instance == this) g_instance = nullptr;
  // The core is intentionally left running until process exit: stopping it
  // here would race the (now joined) iterate thread's teardown, and the
  // OS reclaims everything when the app exits.
}

void XcallLinphonePlugin::EnqueueCommand(std::function<void()> command) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    commands_.push(std::move(command));
  }
  cv_.notify_one();
}

void XcallLinphonePlugin::PushEvent(const std::string &json) {
  std::lock_guard<std::mutex> lock(events_mutex_);
  if (events_.size() >= 200) events_.pop();
  events_.push(json);
}

void XcallLinphonePlugin::WorkerLoop() {
  while (worker_running_) {
    std::queue<std::function<void()>> commands;
    {
      std::unique_lock<std::mutex> lock(mutex_);
      cv_.wait_for(lock, std::chrono::milliseconds(20), [this] {
        return !commands_.empty() || !worker_running_;
      });
      commands.swap(commands_);
    }
    while (!commands.empty()) {
      commands.front()();
      commands.pop();
    }
    if (core_ != nullptr) {
      linphone_core_iterate(core_);
      // Registration state is ALSO polled here (not only via the
      // deprecated core callback) so a silent callback can never leave
      // the UI stuck on "Registering...".
      if (proxy_ != nullptr) {
        const int state =
            static_cast<int>(linphone_proxy_config_get_state(proxy_));
        if (state != last_reg_state_.load()) {
          last_reg_state_.store(state);
          const LinphoneReason reason =
              linphone_proxy_config_get_error(proxy_);
          const char *reason_str = linphone_reason_to_string(reason);
          std::ostringstream json;
          json << "{\"type\":\"registration\",\"accountId\":\""
               << JsonEscape(account_id_) << "\",\"state\":\""
               << RegStateName(state) << "\",\"reason\":\""
               << JsonEscape(reason_str != nullptr ? reason_str : "")
               << "\"}";
          PushEvent(json.str());
        }
      }
    }
  }
}

void XcallLinphonePlugin::EnsureCore(const std::string &stun_server) {
  if (core_ != nullptr) return;
  std::error_code ec;
  std::filesystem::path dir =
      std::filesystem::temp_directory_path(ec) / "xcall-linphone";
  std::filesystem::create_directories(dir, ec);
  const std::string config_path = (dir / "linphonerc").string();

  LinphoneFactory *factory = linphone_factory_get();
  LinphoneCoreCbs *cbs = linphone_factory_create_core_cbs(factory);
  // No registration-state callback: its setter is deprecated in 5.3 and
  // the worker loop polls linphone_proxy_config_get_state() instead.
  linphone_core_cbs_set_call_state_changed(
      cbs, &XcallLinphonePlugin::OnCallStateChanged);
  linphone_core_cbs_set_message_received(cbs,
                                         &XcallLinphonePlugin::OnMessageReceived);
  linphone_core_cbs_set_user_data(cbs, this);

  core_ = linphone_factory_create_core_3(factory, config_path.c_str(),
                                         nullptr, nullptr);
  if (core_ == nullptr) return;
  linphone_core_add_callbacks(core_, cbs);
  linphone_core_set_user_agent(core_, "XCALL", "1.2.0");
  linphone_core_enable_echo_cancellation(core_, TRUE);
  if (!stun_server.empty()) {
    linphone_core_set_stun_server(core_, stun_server.c_str());
  }
  linphone_core_start(core_);
}

void XcallLinphonePlugin::DoRegister(const std::string &account_id,
                                     const std::string &username,
                                     const std::string &password,
                                     const std::string &domain,
                                     const std::string &host, int port,
                                     const std::string &transport,
                                     const std::string &display_name,
                                     const std::string &stun_server) {
  EnsureCore(stun_server);
  if (core_ == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"registration\",\"accountId\":\""
         << JsonEscape(account_id)
         << "\",\"state\":\"failed\",\"reason\":\"Linphone core failed to "
            "start on this PC.\"}";
    PushEvent(json.str());
    return;
  }
  if (!stun_server.empty()) {
    linphone_core_set_stun_server(core_, stun_server.c_str());
  }
  if (proxy_ != nullptr) {
    linphone_core_remove_proxy_config(core_, proxy_);
    linphone_proxy_config_unref(proxy_);
    proxy_ = nullptr;
  }
  account_id_ = account_id;
  last_reg_state_.store(static_cast<int>(LinphoneRegistrationNone));

  const std::string identity = "sip:" + username + "@" + domain;
  const std::string server = "sip:" + host + ":" + std::to_string(port) +
                             ";transport=" +
                             (transport == "TLS" ? "tls" : "udp");

  LinphoneProxyConfig *cfg = linphone_core_create_proxy_config(core_);
  LinphoneAddress *id_addr =
      linphone_core_interpret_url_2(core_, identity.c_str(), FALSE);
  if (id_addr == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"registration\",\"accountId\":\""
         << JsonEscape(account_id)
         << "\",\"state\":\"failed\",\"reason\":\"Could not parse identity "
         << JsonEscape(identity) << "\"}";
    PushEvent(json.str());
    return;
  }
  linphone_proxy_config_set_identity_address(cfg, id_addr);
  linphone_address_unref(id_addr);

  // NOTE: set_server_addr takes the server as a plain string
  // ("sip:host:port;transport=udp"), not a LinphoneAddress.
  linphone_proxy_config_set_server_addr(cfg, server.c_str());

  linphone_proxy_config_set_expires(cfg, 3600);
  linphone_proxy_config_enable_register(cfg, TRUE);

  LinphoneAuthInfo *info = linphone_auth_info_new(
      username.c_str(), nullptr, password.c_str(), nullptr, nullptr,
      domain.c_str());
  linphone_core_add_auth_info(core_, info);
  linphone_auth_info_unref(info);

  linphone_core_add_proxy_config(core_, cfg);
  linphone_core_set_default_proxy_config(core_, cfg);
  proxy_ = cfg;

  if (!display_name.empty()) {
    const std::string contact =
        "\"" + display_name + "\" <" + identity + ">";
    linphone_core_set_primary_contact(core_, contact.c_str());
  } else {
    linphone_core_set_primary_contact(core_, identity.c_str());
  }

  std::ostringstream json;
  json << "{\"type\":\"registration\",\"accountId\":\""
       << JsonEscape(account_id)
       << "\",\"state\":\"progress\",\"reason\":\"Connecting to "
       << JsonEscape(server) << "\"}";
  PushEvent(json.str());
}

void XcallLinphonePlugin::DoUnregister() {
  if (core_ != nullptr && proxy_ != nullptr) {
    linphone_proxy_config_enable_register(proxy_, FALSE);
    linphone_core_remove_proxy_config(core_, proxy_);
    linphone_proxy_config_unref(proxy_);
    proxy_ = nullptr;
  }
  last_reg_state_.store(static_cast<int>(LinphoneRegistrationCleared));
  std::ostringstream json;
  json << "{\"type\":\"registration\",\"accountId\":\""
       << JsonEscape(account_id_)
       << "\",\"state\":\"cleared\",\"reason\":\"Unregistered\"}";
  PushEvent(json.str());
}

void XcallLinphonePlugin::DoCall(int call_id, const std::string &target) {
  if (core_ == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"call_failed\",\"callId\":" << call_id
         << ",\"reason\":\"Linphone core is not running.\"}";
    PushEvent(json.str());
    return;
  }
  LinphoneAddress *addr =
      linphone_core_interpret_url_2(core_, target.c_str(), FALSE);
  if (addr == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"call_failed\",\"callId\":" << call_id
         << ",\"reason\":\"Could not parse target " << JsonEscape(target)
         << "\"}";
    PushEvent(json.str());
    return;
  }
  LinphoneCall *call = linphone_core_invite_address(core_, addr);
  linphone_address_unref(addr);
  if (call == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"call_failed\",\"callId\":" << call_id
         << ",\"reason\":\"The server rejected the call invite.\"}";
    PushEvent(json.str());
    return;
  }
  linphone_call_ref(call);
  calls_[call_id] = call;
}

void XcallLinphonePlugin::DoAnswer(int call_id) {
  LinphoneCall *call = FindCall(call_id);
  if (call != nullptr) linphone_call_accept(call);
}

void XcallLinphonePlugin::DoHangup(int call_id) {
  LinphoneCall *call = FindCall(call_id);
  if (call != nullptr) linphone_call_terminate(call);
}

void XcallLinphonePlugin::DoDtmf(int call_id, char tone) {
  LinphoneCall *call = FindCall(call_id);
  if (call != nullptr) linphone_call_send_dtmf(call, tone);
}

void XcallLinphonePlugin::DoHold(int call_id, bool hold) {
  LinphoneCall *call = FindCall(call_id);
  if (call == nullptr) return;
  if (hold) {
    linphone_call_pause(call);
  } else {
    linphone_call_resume(call);
  }
}

void XcallLinphonePlugin::DoSetMuted(bool muted) {
  if (core_ != nullptr) {
    linphone_core_enable_mic(core_, muted ? FALSE : TRUE);
  }
}

void XcallLinphonePlugin::DoTransfer(int call_id, const std::string &target) {
  LinphoneCall *call = FindCall(call_id);
  if (call != nullptr) linphone_call_transfer(call, target.c_str());
}

void XcallLinphonePlugin::DoCompleteAttendedTransfer(int first_call_id,
                                                     int second_call_id) {
  LinphoneCall *first = FindCall(first_call_id);
  LinphoneCall *second = FindCall(second_call_id);
  if (first != nullptr && second != nullptr) {
    linphone_call_transfer_to_another(first, second);
  }
}

void XcallLinphonePlugin::DoSendMessage(const std::string &target,
                                        const std::string &body) {
  if (core_ == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"message_failed\",\"target\":\"" << JsonEscape(target)
         << "\",\"reason\":\"Linphone core is not running.\"}";
    PushEvent(json.str());
    return;
  }
  LinphoneAddress *addr =
      linphone_core_interpret_url_2(core_, target.c_str(), FALSE);
  if (addr == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"message_failed\",\"target\":\"" << JsonEscape(target)
         << "\",\"reason\":\"Could not parse target.\"}";
    PushEvent(json.str());
    return;
  }
  // Modern (non-deprecated) chat API: params + one-participant list.
  LinphoneChatRoomParams *params = linphone_chat_room_params_new();
  bctbx_list_t *participants = bctbx_list_append(nullptr, addr);
  LinphoneChatRoom *room =
      linphone_core_create_chat_room_6(core_, params, nullptr, participants);
  bctbx_list_free(participants);
  linphone_address_unref(addr);
  if (room == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"message_failed\",\"target\":\"" << JsonEscape(target)
         << "\",\"reason\":\"Could not open a chat room for this peer.\"}";
    PushEvent(json.str());
    return;
  }
  LinphoneChatMessage *msg =
      linphone_chat_room_create_message_from_utf8(room, body.c_str());
  if (msg == nullptr) {
    std::ostringstream json;
    json << "{\"type\":\"message_failed\",\"target\":\"" << JsonEscape(target)
         << "\",\"reason\":\"Could not create the message.\"}";
    PushEvent(json.str());
    return;
  }
  linphone_chat_message_send(msg);
}

LinphoneCall *XcallLinphonePlugin::FindCall(int call_id) {
  auto it = calls_.find(call_id);
  return it == calls_.end() ? nullptr : it->second;
}

int XcallLinphonePlugin::IdForCall(LinphoneCall *call) {
  for (const auto &entry : calls_) {
    if (entry.second == call) return entry.first;
  }
  const int id = next_call_id_.fetch_add(1);
  linphone_call_ref(call);
  calls_[id] = call;
  return id;
}

std::string XcallLinphonePlugin::RemoteOf(LinphoneCall *call,
                                          std::string *display_name_out) {
  if (display_name_out != nullptr) display_name_out->clear();
  const LinphoneAddress *addr = linphone_call_get_remote_address(call);
  if (addr == nullptr) return "";
  const char *name = linphone_address_get_display_name(addr);
  if (name != nullptr && display_name_out != nullptr) {
    *display_name_out = name;
  }
  const char *user = linphone_address_get_username(addr);
  return user != nullptr ? user : "";
}

void XcallLinphonePlugin::EmitCallState(LinphoneCall *call,
                                        LinphoneCallState state,
                                        const char *message) {
  const int id = IdForCall(call);
  std::string mapped;
  bool cleanup = false;
  switch (state) {
    case LinphoneCallStateIncomingReceived:
      mapped = "incoming";
      break;
    case LinphoneCallStateOutgoingInit:
    case LinphoneCallStateOutgoingProgress:
      mapped = "progress";
      break;
    case LinphoneCallStateOutgoingRinging:
      mapped = "ringing";
      break;
    case LinphoneCallStateConnected:
    case LinphoneCallStateStreamsRunning:
    case LinphoneCallStateResuming:
      mapped = "connected";
      break;
    case LinphoneCallStatePausing:
    case LinphoneCallStatePaused:
    case LinphoneCallStatePausedByRemote:
      mapped = "held";
      break;
    case LinphoneCallStateError: {
      mapped = "failed";
      break;
    }
    case LinphoneCallStateEnd:
      mapped = "ended";
      break;
    case LinphoneCallStateReleased:
      mapped = "released";
      cleanup = true;
      break;
    default:
      return;  // Updating / early-media / etc: nothing for the UI.
  }
  std::string display_name;
  const std::string remote = RemoteOf(call, &display_name);
  std::string reason;
  if (state == LinphoneCallStateError) {
    const LinphoneReason r = linphone_call_get_reason(call);
    const char *rs = linphone_reason_to_string(r);
    reason = rs != nullptr ? rs : "";
    if (message != nullptr && message[0] != '\0') {
      if (!reason.empty()) reason += ": ";
      reason += message;
    }
  } else if (message != nullptr) {
    reason = message;
  }
  std::ostringstream json;
  json << "{\"type\":\"call_state\",\"callId\":" << id << ",\"state\":\""
       << mapped << "\",\"remote\":\"" << JsonEscape(remote)
       << "\",\"displayName\":\"" << JsonEscape(display_name)
       << "\",\"reason\":\"" << JsonEscape(reason) << "\"}";
  PushEvent(json.str());
  if (cleanup) {
    auto it = calls_.find(id);
    if (it != calls_.end()) {
      linphone_call_unref(it->second);
      calls_.erase(it);
    }
  }
}

// static
void XcallLinphonePlugin::OnCallStateChanged(LinphoneCore *core,
                                             LinphoneCall *call,
                                             LinphoneCallState state,
                                             const char *message) {
  (void)core;
  if (g_instance == nullptr) return;
  g_instance->EmitCallState(call, state, message);
}

// static
void XcallLinphonePlugin::OnMessageReceived(LinphoneCore *core,
                                            LinphoneChatRoom *room,
                                            LinphoneChatMessage *message) {
  (void)core;
  if (g_instance == nullptr) return;
  std::string from;
  std::string body;
  if (room != nullptr) {
    const LinphoneAddress *peer = linphone_chat_room_get_peer_address(room);
    if (peer != nullptr) {
      const char *user = linphone_address_get_username(peer);
      if (user != nullptr) from = user;
    }
  }
  if (message != nullptr) {
    const char *text = linphone_chat_message_get_utf8_text(message);
    if (text != nullptr) body = text;
  }
  if (body.empty()) return;
  std::ostringstream json;
  json << "{\"type\":\"message\",\"from\":\"" << JsonEscape(from)
       << "\",\"body\":\"" << JsonEscape(body) << "\"}";
  g_instance->PushEvent(json.str());
}

void XcallLinphonePlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue> &method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string &method = method_call.method_name();

  if (method.compare("pollEvents") == 0) {
    flutter::EncodableList out;
    {
      std::lock_guard<std::mutex> lock(events_mutex_);
      while (!events_.empty()) {
        out.push_back(flutter::EncodableValue(events_.front()));
        events_.pop();
      }
    }
    result->Success(flutter::EncodableValue(out));
    return;
  }

  if (method.compare("getRegistrationState") == 0) {
    result->Success(flutter::EncodableValue(
        RegStateName(last_reg_state_.load())));
    return;
  }

  const flutter::EncodableMap *args = GetMapArgs(method_call);

  if (method.compare("initialize") == 0) {
    EnqueueCommand([this] { EnsureCore(""); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("register") == 0) {
    if (args == nullptr) {
      result->Error("bad_args", "register needs an arguments map");
      return;
    }
    const std::string account_id = GetStringArg(*args, "accountId", "");
    const std::string username = GetStringArg(*args, "username", "");
    const std::string password = GetStringArg(*args, "password", "");
    const std::string domain = GetStringArg(*args, "domain", "");
    const std::string host = GetStringArg(*args, "host", domain);
    const int port = GetIntArg(*args, "port", 5060);
    const std::string transport = GetStringArg(*args, "transport", "UDP");
    const std::string display_name = GetStringArg(*args, "displayName", "");
    const std::string stun = GetStringArg(*args, "stun", "");
    EnqueueCommand([this, account_id, username, password, domain, host, port,
                    transport, display_name, stun] {
      DoRegister(account_id, username, password, domain, host, port,
                 transport, display_name, stun);
    });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("unregister") == 0) {
    EnqueueCommand([this] { DoUnregister(); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("call") == 0) {
    if (args == nullptr) {
      result->Error("bad_args", "call needs an arguments map");
      return;
    }
    const std::string target = GetStringArg(*args, "target", "");
    const int id = next_call_id_.fetch_add(1);
    EnqueueCommand([this, id, target] { DoCall(id, target); });
    result->Success(flutter::EncodableValue(id));
    return;
  }

  if (method.compare("answer") == 0) {
    const int id = args != nullptr ? GetIntArg(*args, "callId", 0) : 0;
    EnqueueCommand([this, id] { DoAnswer(id); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("hangup") == 0) {
    const int id = args != nullptr ? GetIntArg(*args, "callId", 0) : 0;
    EnqueueCommand([this, id] { DoHangup(id); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("sendDtmf") == 0) {
    const int id = args != nullptr ? GetIntArg(*args, "callId", 0) : 0;
    const std::string tone =
        args != nullptr ? GetStringArg(*args, "tone", "") : "";
    const char c = tone.empty() ? '\0' : tone[0];
    EnqueueCommand([this, id, c] {
      if (c != '\0') DoDtmf(id, c);
    });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("hold") == 0) {
    const int id = args != nullptr ? GetIntArg(*args, "callId", 0) : 0;
    const bool hold =
        args != nullptr ? GetBoolArg(*args, "hold", false) : false;
    EnqueueCommand([this, id, hold] { DoHold(id, hold); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("setMuted") == 0) {
    const bool muted =
        args != nullptr ? GetBoolArg(*args, "muted", false) : false;
    EnqueueCommand([this, muted] { DoSetMuted(muted); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("setSpeaker") == 0) {
    // Windows has no earpiece: audio already goes to the system default
    // output device, so there is nothing to switch. Recorded as success
    // so the UI toggle stays in sync; documented in README.
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("transfer") == 0) {
    const int id = args != nullptr ? GetIntArg(*args, "callId", 0) : 0;
    const std::string target =
        args != nullptr ? GetStringArg(*args, "target", "") : "";
    EnqueueCommand([this, id, target] { DoTransfer(id, target); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("completeAttendedTransfer") == 0) {
    const int first = args != nullptr ? GetIntArg(*args, "firstCallId", 0) : 0;
    const int second =
        args != nullptr ? GetIntArg(*args, "secondCallId", 0) : 0;
    EnqueueCommand(
        [this, first, second] { DoCompleteAttendedTransfer(first, second); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method.compare("sendMessage") == 0) {
    const std::string target =
        args != nullptr ? GetStringArg(*args, "target", "") : "";
    const std::string body =
        args != nullptr ? GetStringArg(*args, "body", "") : "";
    EnqueueCommand([this, target, body] { DoSendMessage(target, body); });
    result->Success(flutter::EncodableValue(true));
    return;
  }

  result->NotImplemented();
}

}  // namespace xcall_linphone
