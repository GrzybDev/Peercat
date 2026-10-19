#include "single_instance.h"

#include <shellapi.h>

#include "utils.h"
#include "win32_window.h"

namespace {

constexpr wchar_t kMutexName[] = L"Local\\dev.grzyb.peercat";

// How long a later launch waits for an instance that is starting or closing
// before it runs as the instance itself.
constexpr ULONGLONG kInstanceWaitMs = 2000;

// The running instance answers from its message loop, which the engine's start
// (about a second, more on a busy system) and long Dart tasks hold up; a launch
// it does not answer in time is lost, so the wait is generous.
constexpr UINT kHandOverTimeoutMs = 15000;

// Returns this launch's arguments, each followed by a NUL. Paths of existing
// files become absolute, as the running instance has another working
// directory.
std::wstring LaunchPayload() {
  std::wstring payload;
  int count = 0;
  wchar_t** arguments = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  if (arguments == nullptr) {
    return payload;
  }
  for (int i = 1; i < count; i++) {
    std::wstring argument = arguments[i];
    if (::GetFileAttributesW(argument.c_str()) != INVALID_FILE_ATTRIBUTES) {
      const DWORD size =
          ::GetFullPathNameW(argument.c_str(), 0, nullptr, nullptr);
      std::wstring full_path(size, L'\0');
      const DWORD length = ::GetFullPathNameW(argument.c_str(), size,
                                              full_path.data(), nullptr);
      if (length > 0 && length < size) {
        full_path.resize(length);
        argument = std::move(full_path);
      }
    }
    payload += argument;
    payload.push_back(L'\0');
  }
  ::LocalFree(arguments);
  return payload;
}

// Sends this launch's arguments to the running instance's |window|. Returns
// whether the instance took them.
bool HandOver(HWND window) {
  // Built only for a window that receives it: checking the arguments for files
  // can block for seconds on an unreachable network path.
  const std::wstring payload = LaunchPayload();
  DWORD process_id = 0;
  ::GetWindowThreadProcessId(window, &process_id);
  // Windows lets only the process the user just started take the foreground;
  // this passes that right on, so the running instance can come to the front.
  ::AllowSetForegroundWindow(process_id);

  COPYDATASTRUCT data;
  data.dwData = kLaunchMessageTag;
  data.cbData = static_cast<DWORD>(payload.size() * sizeof(wchar_t));
  data.lpData = const_cast<wchar_t*>(payload.data());
  DWORD_PTR accepted = FALSE;
  // Not SMTO_ABORTIFHUNG: Windows calls an instance hung after five seconds
  // without messages, and a busy one still answers once it is done.
  return ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                               reinterpret_cast<LPARAM>(&data),
                               SMTO_NORMAL, kHandOverTimeoutMs,
                               &accepted) != 0 &&
         accepted == TRUE;
}

}  // namespace

SingleInstance::SingleInstance() {
  mutex_ = ::CreateMutexW(nullptr, FALSE, kMutexName);
  const ULONGLONG deadline = ::GetTickCount64() + kInstanceWaitMs;
  DWORD wait_ms = 0;
  while (true) {
    // The window is asked before the mutex, as an instance that took over from
    // a hung one runs without the mutex.
    const HWND window = ::FindWindowW(Win32Window::kClassName, nullptr);
    // A window that outlives a hand-over it did not take belongs to an
    // instance that is busy or hung; running beside it would make a second
    // instance.
    if (window != nullptr && (HandOver(window) || ::IsWindow(window))) {
      handed_over_ = true;
      return;
    }
    if (mutex_ == nullptr) {
      return;
    }
    // An abandoned mutex belonged to an instance that was killed.
    const DWORD wait = ::WaitForSingleObject(mutex_, wait_ms);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) {
      owns_mutex_ = true;
      return;
    }
    // The mutex's owner has no window while it starts or closes; once that
    // takes too long, this launch runs as the instance rather than doing
    // nothing.
    if (wait != WAIT_TIMEOUT || ::GetTickCount64() >= deadline) {
      return;
    }
    wait_ms = 50;
  }
}

SingleInstance::~SingleInstance() {
  if (owns_mutex_) {
    ::ReleaseMutex(mutex_);
  }
  if (mutex_ != nullptr) {
    ::CloseHandle(mutex_);
  }
}

std::vector<std::string> ReadLaunchArguments(const COPYDATASTRUCT& data) {
  std::vector<std::string> arguments;
  if (data.lpData == nullptr) {
    return arguments;
  }
  const std::wstring payload(static_cast<const wchar_t*>(data.lpData),
                             data.cbData / sizeof(wchar_t));
  size_t start = 0;
  while (start < payload.size()) {
    size_t end = payload.find(L'\0', start);
    if (end == std::wstring::npos) {
      end = payload.size();
    }
    std::string argument =
        Utf8FromUtf16(payload.substr(start, end - start).c_str());
    if (!argument.empty()) {
      arguments.push_back(std::move(argument));
    }
    start = end + 1;
  }
  return arguments;
}
