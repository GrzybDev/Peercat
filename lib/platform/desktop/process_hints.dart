import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Tells Windows how much Peercat matters while it waits in the tray: its
/// memory pages are reused first under memory pressure, and its little work
/// runs in the efficiency mode (EcoQoS). Back in front, both are undone.
class ProcessHints {
  // The win32 package binds no SetProcessInformation.
  static final _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final int Function(int, int, Pointer<Void>, int)
  _setProcessInformation = _kernel32
      .lookupFunction<
        Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32),
        int Function(int, int, Pointer<Void>, int)
      >('SetProcessInformation');

  static final int Function() _getCurrentProcess = _kernel32
      .lookupFunction<IntPtr Function(), int Function()>('GetCurrentProcess');

  // PROCESS_INFORMATION_CLASS values.
  static const _memoryPriority = 0;
  static const _powerThrottling = 4;
  static const _memoryPriorityLow = 2;
  static const _memoryPriorityNormal = 5;
  static const _throttlingVersion = 1;
  static const _executionSpeed = 1;

  /// Applies the hints for a hidden or a shown window.
  ///
  /// [hidden] whether the window is hidden in the tray.
  static void apply({required bool hidden}) {
    using((arena) {
      final process = _getCurrentProcess();
      final priority = arena<Uint32>()
        ..value = hidden ? _memoryPriorityLow : _memoryPriorityNormal;
      _setProcessInformation(process, _memoryPriority, priority.cast(), 4);
      // PROCESS_POWER_THROTTLING_STATE: version, control mask, state mask; a
      // shown window hands the decision back to Windows.
      final throttling = arena<Uint32>(3);
      throttling[0] = _throttlingVersion;
      throttling[1] = hidden ? _executionSpeed : 0;
      throttling[2] = hidden ? _executionSpeed : 0;
      _setProcessInformation(process, _powerThrottling, throttling.cast(), 12);
    });
  }
}
