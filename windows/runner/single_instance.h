#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>
#include <vector>

// Marks the WM_COPYDATA message that carries a later launch's arguments, as
// other programs may send WM_COPYDATA too.
inline constexpr ULONG_PTR kLaunchMessageTag = 0x50434154;

// Keeps one Peercat per session: a later launch hands its arguments to the
// running instance's window and exits.
class SingleInstance {
 public:
  // Becomes the instance, or hands this launch over to the running one.
  SingleInstance();
  ~SingleInstance();

  SingleInstance(const SingleInstance&) = delete;
  SingleInstance& operator=(const SingleInstance&) = delete;

  // Whether another instance runs, so this process should exit. That instance
  // got this launch unless it stayed busy or hung for the whole hand-over.
  bool handed_over() const { return handed_over_; }

 private:
  HANDLE mutex_ = nullptr;
  bool owns_mutex_ = false;
  bool handed_over_ = false;
};

// Returns the arguments that a later launch handed over in |data|, encoded in
// UTF-8.
std::vector<std::string> ReadLaunchArguments(const COPYDATASTRUCT& data);

#endif  // RUNNER_SINGLE_INSTANCE_H_
