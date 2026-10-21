#ifndef RUNNER_VELOPACK_HOOKS_H_
#define RUNNER_VELOPACK_HOOKS_H_

// Whether Velopack started this process to run one of its hooks, which
// shows no window and ends at once.
bool IsVelopackHook();

// Runs the hook Velopack asked for; Velopack ends the process.
void RunVelopackHook();

#endif  // RUNNER_VELOPACK_HOOKS_H_
