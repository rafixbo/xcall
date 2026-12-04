#include "include/xcall_linphone/xcall_linphone_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "xcall_linphone_plugin.h"

void XcallLinphonePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  xcall_linphone::XcallLinphonePlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
