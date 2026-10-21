#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"
#include "velopack_hooks.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Velopack's hooks run while it installs, updates or removes Peercat, with
  // no window and no hand-over to a running instance.
  if (IsVelopackHook()) {
    RunVelopackHook();
    return EXIT_SUCCESS;
  }

  // A later launch (a link or file opened from the system) hands its arguments
  // to the running instance and exits before starting an engine of its own.
  SingleInstance single_instance;
  if (single_instance.handed_over()) {
    return EXIT_SUCCESS;
  }

  // A WIN32 program has no console of its own; this shows its output under
  // `flutter run` or a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // The engine and the plugins use COM on this thread.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // On a laptop with two graphics chips the integrated one is enough, and
  // the discrete one can stay asleep.
  project.set_gpu_preference(flutter::GpuPreference::LowPowerPreference);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Peercat", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
