# The Flutter tooling requires that developers have a version of Visual Studio
# installed that includes CMake 3.14 or later. You should not increase this
# version, as doing so will cause the plugin to fail to compile for some
# customers of the plugin.
cmake_minimum_required(VERSION 3.14)

# Project-level configuration.
set(PROJECT_NAME "xcall_linphone")
project(${PROJECT_NAME} LANGUAGES CXX)

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# This value is used when generating builds using this plugin, so it must
# not be changed
set(PLUGIN_NAME "xcall_linphone_plugin")

# Any new source files that you add to the plugin should be added here.
list(APPEND PLUGIN_SOURCES
  "xcall_linphone_plugin.cpp"
  "xcall_linphone_plugin.h"
)

# Define the plugin library target. Its name must not be changed (see comment
# on PLUGIN_NAME above).
add_library(${PLUGIN_NAME} SHARED
  "include/xcall_linphone/xcall_linphone_plugin_c_api.h"
  "xcall_linphone_plugin_c_api.cpp"
  ${PLUGIN_SOURCES}
)

# Apply a standard set of build settings that are configured in the
# application-level CMakeLists.txt. This can be removed for plugins that want
# full control over build settings.
apply_standard_settings(${PLUGIN_NAME})

# Symbols are hidden by default to reduce the chance of accidental conflicts
# between plugins. This should not be removed; any symbols that should be
# exported should be explicitly exported with the FLUTTER_PLUGIN_EXPORT macro.
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
# WIN32_LEAN_AND_MEAN: windows.h must NOT pull in winsock.h — liblinphone
# (via belle-sip) includes winsock2.h, and the two clash (struct
# redefinitions: sockaddr, fd_set, ...). Without this, the plugin fails to
# compile with C2011/C2220 in ws2def.h/winsock2.h.
# NOMINMAX: keep std::min/std::max usable (windows.h macros otherwise win).
# _CRT_SECURE_NO_WARNINGS: MSVC flags snprintf as C4996-deprecated and the
# Flutter build treats warnings as errors (/WX). The snprintf call is
# bounds-checked (fixed 8-byte buffer), so silencing the deprecation is
# safe here.
target_compile_definitions(${PLUGIN_NAME} PRIVATE
  WIN32_LEAN_AND_MEAN
  NOMINMAX
  _CRT_SECURE_NO_WARNINGS
)

# Source include directories and library dependencies. Add any plugin-specific
# dependencies here.
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin)

# === Linphone SDK (Windows) ================================================
# The SDK is NOT committed to the repo. CI assembles an x64 SDK into
# <repo>/windows/linphone-sdk (see .github/workflows/build-apk.yml):
#   include/ — C headers from linphone-sdk-Desktop-5.3.19.zip
#   lib/     — MSVC import libs GENERATED in CI from the DLL exports
#              (dumpbin + lib.exe), because the app ships no .lib files
#   bin/     — the DLL dependency closure from the app installer
# WHY: the official Desktop SDK zip is 32-BIT ONLY (i386 .lib/.dll) and
# Flutter Windows builds are x64-only — linking it fails with 53x
# LNK2019 (CI run 47355104133). The x64 DLLs come from the official
# Linphone 5.3.4 desktop app installer (win64, same 5.3.x era as the
# headers). A local Windows dev can replicate this by hand, or point
# LINPHONE_SDK_DIR at an existing assembled copy.
# Layout expected:
#   <sdk>/include/linphone/linphonecore.h
#   <sdk>/lib/liblinphone.lib + <sdk>/lib/bctoolbox.lib
#   <sdk>/bin/*.dll
if(DEFINED ENV{LINPHONE_SDK_DIR})
  set(LINPHONE_SDK_DIR "$ENV{LINPHONE_SDK_DIR}")
elseif(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../windows/linphone-sdk/include/linphone/linphonecore.h")
  # Local repo layout: plugin at <repo>/plugins/xcall_linphone/windows.
  set(LINPHONE_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../windows/linphone-sdk")
elseif(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../linphone-sdk/include/linphone/linphonecore.h")
  # Build-time layout: Flutter symlinks the plugin into
  # <repo>/windows/flutter/ephemeral/.plugin_symlinks/xcall_linphone/,
  # so the SDK is five directories up from here, not three.
  set(LINPHONE_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../linphone-sdk")
else()
  set(LINPHONE_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../windows/linphone-sdk")
endif()
if(NOT EXISTS "${LINPHONE_SDK_DIR}/include/linphone/linphonecore.h")
  message(FATAL_ERROR "Linphone SDK not found at ${LINPHONE_SDK_DIR}. "
    "Download linphone-sdk-Desktop-5.3.19.zip from "
    "https://download.linphone.org/releases/windows/sdk/ and extract its "
    "win32/include folder there, then add the x64 DLLs + generated "
    ".lib files (see .github/workflows/build-apk.yml), or set "
    "LINPHONE_SDK_DIR.")
endif()
# Normalize to forward slashes: the path usually comes from the
# LINPHONE_SDK_DIR env var with Windows backslashes, and install(FILES
# ...) writes the bundled DLL paths into cmake_install.cmake as quoted
# CMake strings — a path like D:\a\... breaks parsing with "Invalid
# character escape '\a'" and the INSTALL target fails (CI run
# 47377477871). Forward slashes work everywhere in CMake on Windows.
file(TO_CMAKE_PATH "${LINPHONE_SDK_DIR}" LINPHONE_SDK_DIR)
if(NOT EXISTS "${LINPHONE_SDK_DIR}/lib/liblinphone.lib")
  message(FATAL_ERROR "liblinphone.lib not found at ${LINPHONE_SDK_DIR}/lib. "
    "The 32-bit .lib from the SDK zip cannot link into an x64 build — "
    "generate the x64 import lib from the Linphone 5.3.4 app DLLs "
    "(see .github/workflows/build-apk.yml).")
endif()
target_include_directories(${PLUGIN_NAME} PRIVATE "${LINPHONE_SDK_DIR}/include")
# The plugin calls bctbx_list_append/free (bctoolbox) as well as the
# linphone C API, so both import libs are needed.
target_link_libraries(${PLUGIN_NAME} PRIVATE
  "${LINPHONE_SDK_DIR}/lib/liblinphone.lib"
  "${LINPHONE_SDK_DIR}/lib/bctoolbox.lib")

# List of absolute paths to libraries that should be bundled with the plugin.
# Flutter copies these next to xcall.exe. bin/ holds the DLL dependency
# closure assembled by CI (liblinphone + bctoolbox + their deps); the
# tester/bcunit filters are belt-and-braces in case they ever land there.
# api-ms-win-crt-* are Universal CRT API-set stubs — part of Windows 10+
# itself, so they are not bundled (the loader resolves them from System32).
file(GLOB LINPHONE_RUNTIME_DLLS "${LINPHONE_SDK_DIR}/bin/*.dll")
list(FILTER LINPHONE_RUNTIME_DLLS EXCLUDE REGEX "tester\\.dll$")
list(FILTER LINPHONE_RUNTIME_DLLS EXCLUDE REGEX "bcunit\\.dll$")
list(FILTER LINPHONE_RUNTIME_DLLS EXCLUDE REGEX "api-ms-win-.*\\.dll$")
set(xcall_linphone_bundled_libraries
  ${LINPHONE_RUNTIME_DLLS}
  PARENT_SCOPE
)
