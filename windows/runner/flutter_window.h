#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <vector>

#include "win32_window.h"

// The main window: it hosts the Flutter view and hands Dart later launches, the
// system settings the engine does not report and each new taskbar button.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Hands the launches received so far to Dart once it listens for them.
  void DeliverLaunches();

  // The system settings that the engine does not report: whether "Animation
  // effects" is off and whether the taskbar is dark.
  static flutter::EncodableValue SystemSettings();

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Hands later launches to Dart once it listens for them, and tells it the
  // system settings and their changes.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_channel_;

  // The arguments of later launches that Dart has not received yet.
  std::vector<flutter::EncodableList> pending_launches_;

  // Whether Dart listens for later launches.
  bool dart_ready_ = false;

  // Sent each time the shell creates the window's taskbar button, which comes
  // without the progress and overlay icon the previous one had.
  const UINT taskbar_button_created_ =
      RegisterWindowMessage(L"TaskbarButtonCreated");
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
