#include "velopack_hooks.h"

// clang-format off
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
// clang-format on

#include <Velopack.h>

#include <string>

namespace {

constexpr wchar_t kHookPrefix[] = L"--veloapp-";
constexpr wchar_t kAutostartName[] = L"dev.grzyb.peercat";
constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kStartupApprovedKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\"
    L"StartupApproved\\Run";
constexpr wchar_t kClasses[] = L"Software\\Classes\\";
// The notifications plugin registers Peercat's app id with Windows, which
// then keeps Peercat among the apps that send notifications.
constexpr const wchar_t* kNotificationKeys[] = {
    L"Software\\Classes\\AppUserModelId\\dev.grzyb.peercat",
    L"Software\\Microsoft\\Windows\\CurrentVersion\\PushNotifications\\Backup\\"
    L"dev.grzyb.peercat",
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Notifications\\Settings\\"
    L"dev.grzyb.peercat"};

// The kinds Peercat may have registered, as Dart's IntakeKind names them.
constexpr const wchar_t* kTorrentExtensions[] = {L".torrent"};
constexpr const wchar_t* kContainerExtensions[] = {
    L".dlc",      L".ccf", L".rsdf",     L".sfdl", L".sft",
    L".crawljob", L".nzb", L".metalink", L".meta4"};

std::wstring ExecutablePath() {
  wchar_t path[MAX_PATH];
  DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  return std::wstring(path, length);
}

std::wstring ReadDefault(const std::wstring& key) {
  wchar_t value[1024];
  DWORD size = sizeof(value);
  if (::RegGetValueW(HKEY_CURRENT_USER, key.c_str(), nullptr, RRF_RT_REG_SZ,
                     nullptr, value, &size) != ERROR_SUCCESS) {
    return L"";
  }
  return value;
}

void RemoveOpenWith(const wchar_t* extension, const wchar_t* prog_id) {
  ::RegDeleteKeyValueW(
      HKEY_CURRENT_USER,
      (std::wstring(kClasses) + extension + L"\\OpenWithProgids").c_str(),
      prog_id);
}

// Removes what Peercat wrote for the current user, as Windows keeps it
// after the program is gone: autostart, the file and link handlers, the
// entry among the default apps and the notifications' registration.
void BeforeUninstall(void*, const char*) {
  ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kAutostartName);
  ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kStartupApprovedKey,
                       kAutostartName);
  for (const wchar_t* extension : kTorrentExtensions) {
    RemoveOpenWith(extension, L"Peercat.Torrent");
  }
  for (const wchar_t* extension : kContainerExtensions) {
    RemoveOpenWith(extension, L"Peercat.Container");
  }
  for (const wchar_t* prog_id :
       {L"Peercat.Magnet", L"Peercat.Torrent", L"Peercat.Container"}) {
    ::RegDeleteTreeW(HKEY_CURRENT_USER,
                     (std::wstring(kClasses) + prog_id).c_str());
  }
  // The magnet scheme is removed only while it opens this Peercat, as
  // Peercat claims it only when no other program has.
  std::wstring magnet = std::wstring(kClasses) + L"magnet";
  if (ReadDefault(magnet + L"\\shell\\open\\command").find(ExecutablePath()) !=
      std::wstring::npos) {
    ::RegDeleteTreeW(HKEY_CURRENT_USER, magnet.c_str());
  }
  ::RegDeleteTreeW(HKEY_CURRENT_USER, L"Software\\Peercat");
  ::RegDeleteKeyValueW(HKEY_CURRENT_USER, L"Software\\RegisteredApplications",
                       L"Peercat");
  for (const wchar_t* key : kNotificationKeys) {
    ::RegDeleteTreeW(HKEY_CURRENT_USER, key);
  }
  ::SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
}

}  // namespace

bool IsVelopackHook() {
  int count = 0;
  wchar_t** arguments = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  if (arguments == nullptr) {
    return false;
  }
  bool hook = false;
  for (int i = 1; i < count && !hook; i++) {
    hook = std::wstring(arguments[i]).rfind(kHookPrefix, 0) == 0;
  }
  ::LocalFree(arguments);
  return hook;
}

void RunVelopackHook() {
  vpkc_app_set_hook_before_uninstall(&BeforeUninstall);
  vpkc_app_run(nullptr);
}
