import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Windows Job Object helper so child tools (xray / xray-knife / sing-box)
/// stay tied to the app process and die when the app exits.
///
/// Note: Task Manager may still list them by their own .exe name, but they
/// remain children of this app's job and are cleaned up with it.
class WindowsJobObject {
  WindowsJobObject._();

  static final WindowsJobObject instance = WindowsJobObject._();

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _CreateJobObjectW = _kernel32.lookupFunction<
      IntPtr Function(Pointer<Void>, Pointer<Utf16>),
      int Function(Pointer<Void>, Pointer<Utf16>)>('CreateJobObjectW');

  static final _AssignProcessToJobObject = _kernel32.lookupFunction<
      Int32 Function(IntPtr, IntPtr),
      int Function(int, int)>('AssignProcessToJobObject');

  static final _SetInformationJobObject = _kernel32.lookupFunction<
      Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)>('SetInformationJobObject');

  static final _OpenProcess = _kernel32.lookupFunction<
      IntPtr Function(Uint32, Int32, Uint32),
      int Function(int, int, int)>('OpenProcess');

  static final _CloseHandle =
      _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'CloseHandle');

  static const int _jobObjectExtendedLimitInformation = 9;
  static const int _jobObjectLimitKillOnJobClose = 0x00002000;
  static const int _processAllAccess = 0x1F0FFF;
  static const int _processSetQuota = 0x0100;
  static const int _processTerminate = 0x0001;
  static const int _processSetInformation = 0x0200;

  int? _jobHandle;
  bool _initialized = false;

  bool get isSupported => Platform.isWindows;

  void ensureInitialized() {
    if (!isSupported || _initialized) return;
    _initialized = true;

    final job = _CreateJobObjectW(nullptr, nullptr);
    if (job == 0) return;

    // JOBOBJECT_EXTENDED_LIMIT_INFORMATION layout (x64):
    // JOBOBJECT_BASIC_LIMIT_INFORMATION (64 bytes) + io counters / peak sizes...
    // We only need BasicLimitInformation.LimitFlags at offset 16 (x64).
    // Safer: allocate full EXTENDED_LIMIT_INFORMATION (~112-128 bytes) zeroed
    // and set LimitFlags.
    final info = calloc<Uint8>(128);
    try {
      // LimitFlags is at offset 16 in JOBOBJECT_BASIC_LIMIT_INFORMATION on both
      // x86 and x64 (after two LARGE_INTEGER / int64 fields).
      info.cast<Uint32>()[4] = _jobObjectLimitKillOnJobClose;
      final ok = _SetInformationJobObject(
        job,
        _jobObjectExtendedLimitInformation,
        info.cast<Void>(),
        128,
      );
      if (ok == 0) {
        _CloseHandle(job);
        return;
      }
      _jobHandle = job;
    } finally {
      calloc.free(info);
    }
  }

  /// Assigns an already-started process (by PID) to the app job object.
  bool assignPid(int pid) {
    if (!isSupported || pid <= 0) return false;
    ensureInitialized();
    final job = _jobHandle;
    if (job == null) return false;

    final access =
        _processSetQuota | _processTerminate | _processSetInformation;
    final process = _OpenProcess(access, 0, pid);
    if (process == 0) {
      // Fallback with broader access.
      final processAll = _OpenProcess(_processAllAccess, 0, pid);
      if (processAll == 0) return false;
      final ok = _AssignProcessToJobObject(job, processAll);
      _CloseHandle(processAll);
      return ok != 0;
    }

    final ok = _AssignProcessToJobObject(job, process);
    _CloseHandle(process);
    return ok != 0;
  }

  void assignProcess(Process process) {
    assignPid(process.pid);
  }
}
