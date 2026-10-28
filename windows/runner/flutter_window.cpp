#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "single_instance.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  system_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "dev.grzyb.peercat/system",
          &flutter::StandardMethodCodec::GetInstance());
  system_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "ready") {
          dart_ready_ = true;
          DeliverLaunches();
          result->Success();
        } else if (call.method_name() == "settings") {
          result->Success(SystemSettings());
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // Autostart launches with --minimized: the app stays in the tray until the
    // user opens the window.
    const auto arguments = GetCommandLineArguments();
    if (std::find(arguments.begin(), arguments.end(), "--minimized") ==
        arguments.end()) {
      this->Show();
    } else {
      // Drawn once for the first show, the content waits at 0x0 as if
      // hidden, so the engine draws no more frames until then.
      this->SetContentVisible(false);
    }
  });

  // The first frame may be done before the callback above is registered; this
  // makes sure another one follows.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  system_channel_ = nullptr;
  flutter_controller_ = nullptr;

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == taskbar_button_created_ && system_channel_) {
    system_channel_->InvokeMethod("taskbarButtonCreated", nullptr);
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_SETTINGCHANGE: {
      // Windows names a theme change "ImmersiveColorSet".
      const auto* area = reinterpret_cast<const wchar_t*>(lparam);
      if (system_channel_ &&
          (wparam == SPI_SETCLIENTAREAANIMATION ||
           (area != nullptr && wcscmp(area, L"ImmersiveColorSet") == 0))) {
        system_channel_->InvokeMethod(
            "settings", std::make_unique<flutter::EncodableValue>(
                            SystemSettings()));
      }
      break;
    }
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (data == nullptr || data->dwData != kLaunchMessageTag) {
        break;
      }
      // Arrives also while the engine is still starting; queued until Dart
      // listens.
      flutter::EncodableList launch;
      for (std::string& argument : ReadLaunchArguments(*data)) {
        launch.emplace_back(std::move(argument));
      }
      pending_launches_.push_back(std::move(launch));
      DeliverLaunches();
      return TRUE;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

flutter::EncodableValue FlutterWindow::SystemSettings() {
  BOOL animate = TRUE;
  SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
  // Missing on Windows 10 before 1903, whose taskbar is always dark.
  DWORD light_taskbar = 0;
  DWORD size = sizeof(light_taskbar);
  RegGetValue(HKEY_CURRENT_USER,
              L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
              L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr,
              &light_taskbar, &size);
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("reducedMotion"),
       flutter::EncodableValue(!animate)},
      {flutter::EncodableValue("darkTaskbar"),
       flutter::EncodableValue(light_taskbar == 0)},
  });
}

void FlutterWindow::DeliverLaunches() {
  if (!dart_ready_ || !system_channel_) {
    return;
  }
  for (flutter::EncodableList& launch : pending_launches_) {
    system_channel_->InvokeMethod(
        "launch", std::make_unique<flutter::EncodableValue>(std::move(launch)));
  }
  pending_launches_.clear();
}
