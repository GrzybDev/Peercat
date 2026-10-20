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
  launch_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "dev.grzyb.peercat/single_instance",
          &flutter::StandardMethodCodec::GetInstance());
  launch_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "ready") {
          result->NotImplemented();
          return;
        }
        dart_ready_ = true;
        DeliverLaunches();
        result->Success();
      });
  // The engine reports no reduced motion on Windows, so the app asks here.
  motion_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "dev.grzyb.peercat/motion",
          &flutter::StandardMethodCodec::GetInstance());
  motion_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() != "reduced") {
          result->NotImplemented();
          return;
        }
        result->Success(flutter::EncodableValue(MotionReduced()));
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // Autostart launches with --minimized: the app stays in the tray until the
    // user opens the window.
    const auto arguments = GetCommandLineArguments();
    if (std::find(arguments.begin(), arguments.end(), "--minimized") ==
        arguments.end()) {
      this->Show();
    }
  });

  // The first frame may be done before the callback above is registered; this
  // makes sure another one follows.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  launch_channel_ = nullptr;
  motion_channel_ = nullptr;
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

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_SETTINGCHANGE:
      if (wparam == SPI_SETCLIENTAREAANIMATION && motion_channel_) {
        motion_channel_->InvokeMethod(
            "changed",
            std::make_unique<flutter::EncodableValue>(MotionReduced()));
      }
      break;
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

bool FlutterWindow::MotionReduced() {
  BOOL animate = TRUE;
  SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
  return !animate;
}

void FlutterWindow::DeliverLaunches() {
  if (!dart_ready_ || !launch_channel_) {
    return;
  }
  for (flutter::EncodableList& launch : pending_launches_) {
    launch_channel_->InvokeMethod(
        "launch", std::make_unique<flutter::EncodableValue>(std::move(launch)));
  }
  pending_launches_.clear();
}
