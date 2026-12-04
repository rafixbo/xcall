#ifndef FLUTTER_PLUGIN_XCALL_LINPHONE_PLUGIN_H_
#define FLUTTER_PLUGIN_XCALL_LINPHONE_PLUGIN_H_

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <atomic>
#include <condition_variable>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

#include <linphone/linphonecore.h>

namespace xcall_linphone {

// Native SIP engine for Windows: a thin wrapper around the Linphone C API
// (liblinphone 5.3.19, Desktop SDK). One LinphoneCore, one proxy config
// (one native account at a time — same limit as the Android engine).
//
// Threading: ALL Linphone calls happen on a single worker thread, which
// runs linphone_core_iterate() every 20 ms. Method calls from Dart only
// enqueue commands; results come back as JSON events through pollEvents().
// No Flutter API is ever called from the worker thread, so no cross-thread
// engine calls are needed.
class XcallLinphonePlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);

  XcallLinphonePlugin();

  virtual ~XcallLinphonePlugin();

  // Disallow copy and assign.
  XcallLinphonePlugin(const XcallLinphonePlugin &) = delete;
  XcallLinphonePlugin &operator=(const XcallLinphonePlugin &) = delete;

  // Called when a method is called on this plugin's channel from Dart.
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue> &method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

 private:
  // ---- worker thread -------------------------------------------------------
  void WorkerLoop();
  void EnqueueCommand(std::function<void()> command);
  void PushEvent(const std::string &json);
  // The Do* methods run ONLY on the worker thread.
  void EnsureCore(const std::string &stun_server);
  void DoRegister(const std::string &account_id, const std::string &username,
                  const std::string &password, const std::string &domain,
                  const std::string &host, int port,
                  const std::string &transport,
                  const std::string &display_name,
                  const std::string &stun_server);
  void DoUnregister();
  void DoCall(int call_id, const std::string &target);
  void DoAnswer(int call_id);
  void DoHangup(int call_id);
  void DoDtmf(int call_id, char tone);
  void DoHold(int call_id, bool hold);
  void DoSetMuted(bool muted);
  void DoTransfer(int call_id, const std::string &target);
  void DoCompleteAttendedTransfer(int first_call_id, int second_call_id);
  void DoSendMessage(const std::string &target, const std::string &body);
  LinphoneCall *FindCall(int call_id);
  int IdForCall(LinphoneCall *call);
  void EmitCallState(LinphoneCall *call, LinphoneCallState state,
                     const char *message);
  std::string RemoteOf(LinphoneCall *call, std::string *display_name_out);

  // Linphone C callbacks (run on the worker thread via iterate()).
  // NOTE: there is deliberately no registration-state callback here:
  // the core-callback setter for it is deprecated in 5.3, and the
  // worker loop polls linphone_proxy_config_get_state() instead, which
  // can never go silent.
  static void OnCallStateChanged(LinphoneCore *core, LinphoneCall *call,
                                 LinphoneCallState state, const char *message);
  static void OnMessageReceived(LinphoneCore *core, LinphoneChatRoom *room,
                                LinphoneChatMessage *message);

  std::thread worker_thread_;
  std::atomic<bool> worker_running_{false};
  std::mutex mutex_;
  std::condition_variable cv_;
  std::queue<std::function<void()>> commands_;
  std::mutex events_mutex_;
  std::queue<std::string> events_;
  std::atomic<int> next_call_id_{1};

  // All of the below are touched ONLY on the worker thread.
  LinphoneCore *core_ = nullptr;
  LinphoneProxyConfig *proxy_ = nullptr;
  std::map<int, LinphoneCall *> calls_;
  std::string account_id_;
  // Atomic: read from the platform thread by getRegistrationState,
  // written on the worker thread. 0 == LinphoneRegistrationNone.
  std::atomic<int> last_reg_state_{0};
  std::string stun_server_;
};

}  // namespace xcall_linphone

#endif  // FLUTTER_PLUGIN_XCALL_LINPHONE_PLUGIN_H_
