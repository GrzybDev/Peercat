#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <vector>

#include "win32_window.h"

// The main window: it hosts the Flutter view and hands Dart later launches and
// the system settings the engine does not report.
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

  // Whether "Animation effects" is off in the Windows settings.
  static bool MotionReduced();

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Tells when Dart listens for later launches, and hands them over.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      launch_channel_;

  // Tells Dart whether Windows asks for reduced motion, and when that
  // changes.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      motion_channel_;

  // The arguments of later launches that Dart has not received yet.
  std::vector<flutter::EncodableList> pending_launches_;

  // Whether Dart listens for later launches.
  bool dart_ready_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
