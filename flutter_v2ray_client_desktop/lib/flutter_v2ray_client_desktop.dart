import 'dart:io';
import 'dart:async';
import 'dart:convert';
export 'v2ray_parser.dart';
import 'utils/utils.dart';
import 'utils/windows_job_object.dart';
import 'package:path/path.dart' as path;

/// Defines the type of delay measurement method for server latency checks.
///
/// - [http]: Measures HTTP connection delay
/// - [tcp]: Measures TCP connection establishment time
enum DelayType { http, tcp }

/// Defines how the V2Ray proxy connection is established.
///
/// - [proxy]: Direct proxy mode (application level)
/// - [systemProxy]: System-wide proxy configuration
/// - [vpn]: VPN/TUN mode (requires administrator/root for the tunnel process)
enum ConnectionType { proxy, systemProxy, vpn }

/// Represents the current state of the V2Ray connection.
///
/// - [connected]: V2Ray is actively connected
/// - [disconnected]: V2Ray is not connected
enum ConnectionState { connected, disconnected }

/// Default SOCKS5 proxy endpoint used by Xray core.
const String _proxyEndpoint = 'socks://127.0.0.1:10808';

/// Represents the current status and statistics of a V2Ray connection.
///
/// This class provides real-time information about connection state,
/// traffic usage, and connection duration.
class V2rayStatus {
  /// Time elapsed since the connection was established.
  final Duration duration;

  /// Current connection state (connected or disconnected).
  final ConnectionState state;

  /// Current download speed in bytes per second.
  final int download;

  /// Current upload speed in bytes per second.
  final int upload;

  /// Total bytes downloaded since connection started.
  final int totalDownload;

  /// Total bytes uploaded since connection started.
  final int totalUpload;

  /// Creates a new [V2rayStatus] instance.
  ///
  /// All parameters are optional and default to zero/disconnected state.
  const V2rayStatus({
    this.duration = const Duration(),
    this.state = ConnectionState.disconnected,
    this.download = 0,
    this.upload = 0,
    this.totalDownload = 0,
    this.totalUpload = 0,
  });

  @override
  String toString() {
    return 'V2rayStatus(duration: $duration, state: $state, download: $download, upload: $upload, totalDownload: $totalDownload, totalUpload: $totalUpload)';
  }
}

/// A Flutter plugin for integrating V2Ray/Xray proxy clients on desktop platforms.
///
/// This class manages V2Ray connections, system proxy configuration, and VPN/TUN
/// mode operations for Windows, macOS, and Linux platforms.
///
/// Features:
/// - Multiple connection types (proxy, system proxy, VPN)
/// - Real-time traffic statistics
/// - Server delay measurement
/// - Cross-platform support
///
/// Example:
/// ```dart
/// final client = FlutterV2rayClientDesktop(
///   logListener: (log) => print(log),
///   statusListener: (status) => print(status),
/// );
///
/// await client.startV2Ray(
///   config: configJson,
///   connectionType: ConnectionType.systemProxy,
/// );
/// ```
class FlutterV2rayClientDesktop {
  /// Callback function that receives log messages from Xray and Sing-Box cores.
  final void Function(String log) logListener;

  /// Callback function that receives real-time connection status updates.
  final void Function(V2rayStatus status) statusListener;

  /// Process handle for the Xray core instance (non-Windows, or unused on Windows).
  Process? _xray;

  /// Windows xray is supervised by a helper that watches the app PID so End Task
  /// also terminates xray (Job Objects are unreliable under Flutter's own job).
  bool _windowsXrayManaged = false;
  String? _windowsXrayStopFile;
  String? _windowsXrayControlDir;
  int? _windowsXrayPid;

  /// Process handle for the Sing-Box core instance (used for VPN/TUN mode).
  Process? _singbox;

  /// Last sudo password used to start sing-box (Linux/macOS), for clean shutdown.
  String? _singboxSudoPassword;

  /// Windows elevated sing-box is managed via a helper script + stop signal file
  /// (so the Flutter UI can stay non-elevated).
  bool _windowsElevatedSingBox = false;
  String? _windowsSingBoxStopFile;
  String? _windowsSingBoxReadyFile;
  String? _windowsSingBoxControlDir;

  /// Timer for periodic status updates.
  Timer? _statusTimer;

  /// Guards against in-flight status callbacks after [stopV2Ray].
  /// Timer.periodic async ticks can still complete after cancel().
  bool _statusReportingEnabled = false;

  /// Wall-clock time when the connection became ready (after proxy/tunnel setup).
  /// Used for displayed duration so Xray process uptime (which starts earlier)
  /// does not jump the timer ahead after connect.
  DateTime? _connectionReadyAt;

  /// Currently active connection type.
  ConnectionType _connectionType = ConnectionType.systemProxy;

  /// Creates a new instance of [FlutterV2rayClientDesktop].
  ///
  /// [logListener] receives all log messages from the proxy cores.
  /// [statusListener] receives periodic status updates including traffic stats.
  FlutterV2rayClientDesktop(
      {required this.logListener, required this.statusListener}) {
    if (Platform.isWindows) {
      // Keep a long-lived job handle so child tools die with the app.
      WindowsJobObject.instance.ensureInitialized();
    }
  }

  /// Starts the Xray core process with the provided configuration.
  ///
  /// Returns `false` if Xray exits immediately (bad config / crash).
  Future<bool> _runXRay(String config) async {
    // Always clear our tracked instance and any leftover xray process
    // (e.g. from a previous session or another app) before starting.
    await _stopXRay();
    await _killOrphanXrayProcesses();

    // Get the path to Xray executable
    final xpath = await geResPath();
    if (xpath == null) return false;

    final configPath = path.join(xpath, 'config.json');
    final sanitized = sanitizeXrayConfig(config);
    await File(configPath).writeAsString(sanitized);

    if (Platform.isWindows) {
      return _runWindowsXrayWithWatchdog(
        xrayDir: xpath,
        configPath: configPath,
      );
    }

    // Start Xray process
    final started = await Process.start(path.join(xpath, 'xray'), [
      'run',
      '-c',
      configPath,
    ]);
    _xray = started;

    // Listen to stdout/stderr for logging
    started.stdout.listen((event) {
      logListener.call("[Xray] ${utf8.decode(event)}");
    });
    started.stderr.listen((event) {
      logListener.call("[Xray][err] ${utf8.decode(event)}");
    });
    started.exitCode.then((code) {
      logListener.call('[Xray] exited with code $code');
      if (identical(_xray, started)) {
        _xray = null;
      }
    });

    // Fail fast if config is rejected (common with Xray 26.7+ VLESS rules).
    await Future.delayed(const Duration(milliseconds: 800));
    if (_xray == null) {
      logListener.call('[Xray][err] failed to stay running after start');
      return false;
    }

    logListener.call('[Xray] started');
    return true;
  }

  /// Starts xray under a non-elevated helper that exits (and kills xray) when
  /// the Flutter app PID disappears — required because End Task does not
  /// reliably kill Job Object children for this host process.
  Future<bool> _runWindowsXrayWithWatchdog({
    required String xrayDir,
    required String configPath,
  }) async {
    var xrayExe = path.join(xrayDir, 'xray');
    if (!xrayExe.toLowerCase().endsWith('.exe')) {
      xrayExe = '$xrayExe.exe';
    }
    if (!await File(xrayExe).exists()) {
      logListener.call('[Xray][err] executable not found: $xrayExe');
      return false;
    }

    final controlDir = await Directory.systemTemp.createTemp(
      'flutter_v2ray_xray_',
    );
    final stopFile = path.join(controlDir.path, 'stop');
    final readyFile = path.join(controlDir.path, 'ready');
    final pidFile = path.join(controlDir.path, 'pid');
    final scriptFile = File(path.join(controlDir.path, 'run_watchdog.ps1'));
    final appPid = pid;

    final script =
        '''
\$ErrorActionPreference = 'Stop'
\$exe = '${_psSingleQuote(xrayExe)}'
\$workdir = '${_psSingleQuote(xrayDir)}'
\$config = '${_psSingleQuote(configPath)}'
\$pidFile = '${_psSingleQuote(pidFile)}'
\$stopFile = '${_psSingleQuote(stopFile)}'
\$readyFile = '${_psSingleQuote(readyFile)}'
\$appPid = $appPid
if (Test-Path -LiteralPath \$stopFile) { Remove-Item -LiteralPath \$stopFile -Force }
if (Test-Path -LiteralPath \$readyFile) { Remove-Item -LiteralPath \$readyFile -Force }
\$p = Start-Process -FilePath \$exe -ArgumentList @('run','-c',\$config) -WorkingDirectory \$workdir -WindowStyle Hidden -PassThru
Set-Content -LiteralPath \$pidFile -Value \$p.Id -Encoding ASCII
Set-Content -LiteralPath \$readyFile -Value '1' -Encoding ASCII
while (-not (Test-Path -LiteralPath \$stopFile)) {
  if (\$p.HasExited) { exit \$p.ExitCode }
  if (-not (Get-Process -Id \$appPid -ErrorAction SilentlyContinue)) {
    try { Stop-Process -Id \$p.Id -Force -ErrorAction SilentlyContinue } catch {}
    exit 0
  }
  Start-Sleep -Milliseconds 400
}
try { Stop-Process -Id \$p.Id -Force -ErrorAction SilentlyContinue } catch {}
Remove-Item -LiteralPath \$stopFile,\$pidFile,\$readyFile -Force -ErrorAction SilentlyContinue
''';

    await scriptFile.writeAsString(script);

    await Process.start('powershell', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      scriptFile.path,
    ]);

    for (var i = 0; i < 40; i++) {
      if (await File(readyFile).exists()) {
        _windowsXrayManaged = true;
        _windowsXrayStopFile = stopFile;
        _windowsXrayControlDir = controlDir.path;
        try {
          _windowsXrayPid = int.tryParse(
            (await File(pidFile).readAsString()).trim(),
          );
        } catch (_) {}
        if (_windowsXrayPid != null) {
          WindowsJobObject.instance.assignPid(_windowsXrayPid!);
        }
        logListener.call('[Xray] started (watchdog)');
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }

    logListener.call('[Xray][err] failed to start under watchdog');
    try {
      await controlDir.delete(recursive: true);
    } catch (_) {}
    return false;
  }

  /// Stops the Xray core process if it's running.
  Future<void> _stopXRay() async {
    if (_windowsXrayManaged) {
      await _stopWindowsXrayWatchdog();
      return;
    }

    if (_xray == null) {
      return;
    }
    try {
      _xray!.kill();
    } catch (_) {}
    _xray = null;
  }

  Future<void> _stopWindowsXrayWatchdog() async {
    final stopFile = _windowsXrayStopFile;
    final controlDir = _windowsXrayControlDir;
    final xrayPid = _windowsXrayPid;

    if (stopFile != null) {
      try {
        await File(stopFile).writeAsString('1');
      } catch (_) {}
    }

    if (xrayPid != null) {
      try {
        await Process.run('taskkill', ['/F', '/PID', '$xrayPid', '/T']);
      } catch (_) {}
    }

    // Wait briefly for helper cleanup.
    await Future.delayed(const Duration(milliseconds: 300));

    _windowsXrayManaged = false;
    _windowsXrayStopFile = null;
    _windowsXrayControlDir = null;
    _windowsXrayPid = null;
    _xray = null;

    if (controlDir != null) {
      try {
        await Directory(controlDir).delete(recursive: true);
      } catch (_) {}
    }

    logListener.call('[Xray] stopped (watchdog)');
  }

  /// Kills leftover xray processes that this client does not track.
  Future<void> _killOrphanXrayProcesses() async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run('taskkill', [
          '/F',
          '/IM',
          'xray.exe',
          '/T',
        ]);
        if (result.exitCode == 0) {
          logListener.call('[Xray] killed existing xray.exe process(es)');
        }
        await Future.delayed(const Duration(milliseconds: 400));
        return;
      }

      if (Platform.isLinux || Platform.isMacOS) {
        await Process.run('pkill', ['-f', 'xray run']);
        await Future.delayed(const Duration(milliseconds: 400));
      }
    } catch (e) {
      logListener.call('[Xray] orphan kill skipped/failed: $e');
    }
  }

  /// Starts the Sing-Box process for VPN/TUN mode operation.
  ///
  /// [sudoPassword] is required for Linux/macOS to grant necessary privileges.
  /// On Windows the Flutter app runs elevated (requireAdministrator), so
  /// sing-box is started directly in the same privilege level.
  /// Returns `false` if start failed.
  Future<bool> _runSingBox({String? sudoPassword}) async {
    // Always clear our tracked instance and any leftover sing-box process
    // (e.g. from a previous session or another app) before starting.
    await _stopSingBox();
    await _killOrphanSingBoxProcesses(sudoPassword: sudoPassword);

    final xpath = await geResPath();
    if (xpath == null) return false;

    // On macOS, config files and resources are in the parent Resources directory
    // while binaries are in arch-specific subdirectories (arm64/x64)
    final resourcesPath = Platform.isMacOS ? path.dirname(xpath) : xpath;
    final configPath = path.join(resourcesPath, 'tun.json');
    final singBoxPath = path.join(xpath, 'sing-box');
    final env = <String, String>{
      ...Platform.environment,
      'ENABLE_DEPRECATED_SPECIAL_OUTBOUNDS': 'true',
    };

    // Flutter may copy binaries without the execute bit on Linux/macOS.
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['+x', singBoxPath, path.join(xpath, 'xray')]);
    }

    if (Platform.isWindows) {
      return _runWindowsSingBoxDirect(
        singBoxPath: singBoxPath,
        resourcesPath: resourcesPath,
        configPath: configPath,
        env: env,
      );
    }

    final needsSudo =
        (Platform.isLinux || Platform.isMacOS) &&
        sudoPassword != null &&
        sudoPassword.isNotEmpty;
    if ((Platform.isLinux || Platform.isMacOS) && !needsSudo) {
      logListener.call(
        '[sing-box][err] sudo password is required for TUN mode on Linux/macOS',
      );
      return false;
    }

    if (needsSudo) {
      _singboxSudoPassword = sudoPassword;
      _singbox = await Process.start(
        'sudo',
        [
          '-S', // Read password from stdin
          '-p', '', // No password prompt on stderr
          singBoxPath,
          'run',
          '-c',
          configPath,
        ],
        workingDirectory: resourcesPath,
        environment: env,
      );
    } else {
      _singboxSudoPassword = null;
      _singbox = await Process.start(
        singBoxPath,
        ['run', '-c', configPath],
        workingDirectory: resourcesPath,
        environment: env,
      );
    }

    // Attach listeners before feeding sudo password so early failures are logged.
    final started = _singbox!;
    started.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => logListener.call('[sing-box] $line'));
    started.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => logListener.call('[sing-box][err] $line'));
    started.exitCode.then((code) {
      logListener.call('[sing-box] exited with code $code');
      if (identical(_singbox, started)) {
        _singbox = null;
        _singboxSudoPassword = null;
      }
    });

    if (needsSudo) {
      started.stdin.writeln(sudoPassword);
      await started.stdin.flush();
      await started.stdin.close();
    }

    // Give sudo/sing-box a moment to fail fast (bad password / config).
    await Future.delayed(const Duration(milliseconds: 500));
    if (_singbox == null) {
      logListener.call('[sing-box][err] failed to stay running after start');
      return false;
    }

    logListener.call('[sing-box] started');
    return true;
  }

  /// Kills leftover sing-box processes that this client does not track
  /// (orphans from a previous run, crash, or another instance).
  Future<void> _killOrphanSingBoxProcesses({String? sudoPassword}) async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run('taskkill', [
          '/F',
          '/IM',
          'sing-box.exe',
          '/T',
        ]);
        if (result.exitCode == 0) {
          logListener.call('[sing-box] killed existing sing-box.exe process(es)');
        }
        // Give the OS a moment to release TUN/Wintun handles.
        await Future.delayed(const Duration(milliseconds: 400));
        return;
      }

      if (Platform.isLinux || Platform.isMacOS) {
        final password = sudoPassword ?? _singboxSudoPassword;
        if (password != null && password.isNotEmpty) {
          final killer = await Process.start(
            'sudo',
            ['-S', '-p', '', 'pkill', '-f', 'sing-box run'],
            environment: Platform.environment,
          );
          killer.stdin.writeln(password);
          await killer.stdin.close();
          await killer.exitCode.timeout(const Duration(seconds: 3));
        } else {
          await Process.run('pkill', ['-f', 'sing-box run']);
        }
        await Future.delayed(const Duration(milliseconds: 400));
      }
    } catch (e) {
      logListener.call('[sing-box] orphan kill skipped/failed: $e');
    }
  }

  String _psSingleQuote(String value) => value.replaceAll("'", "''");

  /// Starts sing-box in the same elevated process tree as the Flutter app.
  Future<bool> _runWindowsSingBoxDirect({
    required String singBoxPath,
    required String resourcesPath,
    required String configPath,
    required Map<String, String> env,
  }) async {
    final singBoxExe =
        singBoxPath.toLowerCase().endsWith('.exe')
            ? singBoxPath
            : '$singBoxPath.exe';

    if (!await File(singBoxExe).exists()) {
      logListener.call('[sing-box][err] executable not found: $singBoxExe');
      return false;
    }
    if (!await File(configPath).exists()) {
      logListener.call('[sing-box][err] config not found: $configPath');
      return false;
    }

    try {
      final started = await Process.start(
        singBoxExe,
        ['run', '-c', configPath],
        workingDirectory: resourcesPath,
        environment: env,
      );
      _singbox = started;
      _windowsElevatedSingBox = false;

      started.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => logListener.call('[sing-box] $line'));
      started.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => logListener.call('[sing-box][err] $line'));
      started.exitCode.then((code) {
        logListener.call('[sing-box] exited with code $code');
        if (identical(_singbox, started)) {
          _singbox = null;
        }
      });

      WindowsJobObject.instance.assignPid(started.pid);

      // Fail fast if config/driver rejects start.
      await Future.delayed(const Duration(milliseconds: 800));
      if (_singbox == null) {
        logListener.call('[sing-box][err] failed to stay running after start');
        return false;
      }

      logListener.call('[sing-box] started (elevated app)');
      return true;
    } catch (e) {
      logListener.call('[sing-box][err] failed to start: $e');
      _singbox = null;
      return false;
    }
  }

  /// Starts sing-box elevated on Windows without elevating the Flutter UI.
  ///
  /// Kept as fallback for builds that do not use requireAdministrator.
  /// Shows one UAC prompt. Stop is done by writing a signal file (no second UAC).
  Future<bool> _runWindowsElevatedSingBox({
    required String singBoxPath,
    required String resourcesPath,
    required String configPath,
  }) async {
    final singBoxExe =
        singBoxPath.toLowerCase().endsWith('.exe')
            ? singBoxPath
            : '$singBoxPath.exe';

    if (!await File(singBoxExe).exists()) {
      logListener.call('[sing-box][err] executable not found: $singBoxExe');
      return false;
    }

    final controlDir = await Directory.systemTemp.createTemp(
      'flutter_v2ray_singbox_',
    );
    final stopFile = path.join(controlDir.path, 'stop');
    final readyFile = path.join(controlDir.path, 'ready');
    final pidFile = path.join(controlDir.path, 'pid');
    final scriptFile = File(path.join(controlDir.path, 'run_elevated.ps1'));
    // Elevated sing-box cannot join our non-elevated Job Object, so the helper
    // watches this app PID and kills sing-box if the app disappears.
    final appPid = pid;

    final script =
        '''
\$ErrorActionPreference = 'Stop'
\$exe = '${_psSingleQuote(singBoxExe)}'
\$workdir = '${_psSingleQuote(resourcesPath)}'
\$config = '${_psSingleQuote(configPath)}'
\$pidFile = '${_psSingleQuote(pidFile)}'
\$stopFile = '${_psSingleQuote(stopFile)}'
\$readyFile = '${_psSingleQuote(readyFile)}'
\$appPid = $appPid
\$env:ENABLE_DEPRECATED_SPECIAL_OUTBOUNDS = 'true'
if (Test-Path -LiteralPath \$stopFile) { Remove-Item -LiteralPath \$stopFile -Force }
if (Test-Path -LiteralPath \$readyFile) { Remove-Item -LiteralPath \$readyFile -Force }
# Kill any leftover elevated/non-elevated sing-box before starting a new one.
Get-Process -Name 'sing-box' -ErrorAction SilentlyContinue | ForEach-Object {
  try { Stop-Process -Id \$_.Id -Force -ErrorAction SilentlyContinue } catch {}
}
Start-Sleep -Milliseconds 500
\$p = Start-Process -FilePath \$exe -ArgumentList @('run','-c',\$config) -WorkingDirectory \$workdir -WindowStyle Hidden -PassThru
Set-Content -LiteralPath \$pidFile -Value \$p.Id -Encoding ASCII
Set-Content -LiteralPath \$readyFile -Value '1' -Encoding ASCII
while (-not (Test-Path -LiteralPath \$stopFile)) {
  if (\$p.HasExited) { exit \$p.ExitCode }
  # If Glide VPN was killed, also stop elevated sing-box.
  if (-not (Get-Process -Id \$appPid -ErrorAction SilentlyContinue)) {
    try { Stop-Process -Id \$p.Id -Force -ErrorAction SilentlyContinue } catch {}
    exit 0
  }
  Start-Sleep -Milliseconds 400
}
try { Stop-Process -Id \$p.Id -Force -ErrorAction SilentlyContinue } catch {}
Remove-Item -LiteralPath \$stopFile,\$pidFile,\$readyFile -Force -ErrorAction SilentlyContinue
''';

    await scriptFile.writeAsString(script);

    final launch = await Process.run('powershell', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      "Start-Process -FilePath 'powershell' -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','${_psSingleQuote(scriptFile.path)}') -Verb RunAs -WindowStyle Hidden",
    ]);

    if (launch.exitCode != 0) {
      logListener.call(
        '[sing-box][err] failed to request administrator elevation '
        '(exit ${launch.exitCode}): ${launch.stderr}',
      );
      try {
        await controlDir.delete(recursive: true);
      } catch (_) {}
      return false;
    }

    // Wait for UAC acceptance + sing-box start (ready file).
    for (var i = 0; i < 60; i++) {
      if (await File(readyFile).exists()) {
        _windowsElevatedSingBox = true;
        _windowsSingBoxStopFile = stopFile;
        _windowsSingBoxReadyFile = readyFile;
        _windowsSingBoxControlDir = controlDir.path;
        // Best-effort: elevated processes usually cannot join our job.
        try {
          final singBoxPid = int.tryParse(
            (await File(pidFile).readAsString()).trim(),
          );
          if (singBoxPid != null) {
            WindowsJobObject.instance.assignPid(singBoxPid);
          }
        } catch (_) {}
        logListener.call('[sing-box] started (elevated)');
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 500));
    }

    logListener.call(
      '[sing-box][err] administrator elevation denied or timed out',
    );
    try {
      await controlDir.delete(recursive: true);
    } catch (_) {}
    return false;
  }

  /// Stops the Sing-Box process if it's running.
  Future<void> _stopSingBox() async {
    if (_windowsElevatedSingBox) {
      await _stopWindowsElevatedSingBox();
      return;
    }

    if (_singbox == null) {
      return;
    }

    // Root-owned sing-box (via sudo) may survive killing the sudo parent.
    final sudoPassword = _singboxSudoPassword;
    if ((Platform.isLinux || Platform.isMacOS) &&
        sudoPassword != null &&
        sudoPassword.isNotEmpty) {
      try {
        final killer = await Process.start(
          'sudo',
          ['-S', '-p', '', 'pkill', '-f', 'sing-box run'],
          environment: Platform.environment,
        );
        killer.stdin.writeln(sudoPassword);
        await killer.stdin.close();
        await killer.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    try {
      _singbox?.kill();
    } catch (_) {}
    _singbox = null;
    _singboxSudoPassword = null;
  }

  Future<void> _stopWindowsElevatedSingBox() async {
    final stopFile = _windowsSingBoxStopFile;
    final readyFile = _windowsSingBoxReadyFile;
    final controlDir = _windowsSingBoxControlDir;

    if (stopFile != null) {
      try {
        await File(stopFile).writeAsString('1');
      } catch (e) {
        logListener.call('[sing-box][err] failed to signal stop: $e');
      }

      for (var i = 0; i < 40; i++) {
        final readyExists =
            readyFile != null && await File(readyFile).exists();
        if (!readyExists) break;
        await Future.delayed(const Duration(milliseconds: 250));
      }
    }

    _windowsElevatedSingBox = false;
    _windowsSingBoxStopFile = null;
    _windowsSingBoxReadyFile = null;
    _windowsSingBoxControlDir = null;

    if (controlDir != null) {
      try {
        await Directory(controlDir).delete(recursive: true);
      } catch (_) {}
    }

    logListener.call('[sing-box] stopped (elevated)');
  }

  /// Starts a periodic timer that queries Xray's API for connection statistics.
  ///
  /// Updates are sent every second via the [statusListener] callback.
  /// Tracks both instantaneous speeds and cumulative traffic.
  _startStatusTimer() async {
    final xpath = await geResPath();
    if (xpath == null) return;

    // Track previous values to calculate speed deltas
    int previousDown = 0;
    int previousUp = 0;

    _statusReportingEnabled = true;

    // Query stats every second
    _statusTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!_statusReportingEnabled) {
        timer.cancel();
        return;
      }
      try {
        final exe = path.join(xpath, 'xray');

        final int durationSeconds = _connectionReadyAt == null
            ? 0
            : DateTime.now().difference(_connectionReadyAt!).inSeconds;

        // Query traffic statistics via Xray API
        final statsRes = await Process.run(exe, [
          'api',
          'statsquery',
          '--server=127.0.0.1:10085',
        ]);
        if (!_statusReportingEnabled) return;
        final statsOut = ('${statsRes.stdout}${statsRes.stderr}').trim();
        int upload = 0;
        int download = 0;
        try {
          final statsJson = jsonDecode(statsOut) as Map<String, dynamic>;
          final List<dynamic> statList =
              (statsJson['stat'] as List<dynamic>?) ?? const [];

          // Parse upload and download values from stats
          for (final item in statList) {
            if (item is Map<String, dynamic>) {
              final name = item['name']?.toString() ?? '';
              final value = (item['value'] as num?)?.toInt() ?? 0;
              if (name.contains('outbound>>>proxy>>>traffic>>>uplink') ||
                  name.endsWith('outbound>>>proxy>>>uplink')) {
                upload = value;
              }
              if (name.contains('outbound>>>proxy>>>traffic>>>downlink') ||
                  name.endsWith('outbound>>>proxy>>>downlink')) {
                download = value;
              }
            }
          }
        } catch (_) {
          upload = 0;
          download = 0;
        }

        if (!_statusReportingEnabled) return;

        // Calculate speed as delta from previous reading
        statusListener.call(
          V2rayStatus(
            upload: upload - previousUp,
            state: ConnectionState.connected,
            download: download - previousDown,
            totalUpload: upload,
            totalDownload: download,
            duration: Duration(seconds: durationSeconds < 0 ? 0 : durationSeconds),
          ),
        );

        // Update previous values for next iteration
        previousUp = upload;
        previousDown = download;
      } catch (_) {
        // Silently ignore errors (connection might be starting/stopping)
      }
    });
  }

  /// Configures system proxy settings on macOS using networksetup.
  ///
  /// [proxy] is the proxy URL (e.g., 'socks://127.0.0.1:10808').
  /// Pass an empty string to disable the proxy.
  ///
  /// Note: Currently targets Wi-Fi interface only.
  Future<void> _setDarwinSystemProxy(String proxy) async {
    if (proxy.isEmpty) {
      // Disable both SOCKS and web proxy
      await Process.run("networksetup", [
        "-setsocksfirewallproxystate",
        "wi-fi",
        "off",
      ]);
      await Process.run("networksetup", ["-setwebproxystate", "wi-fi", "off"]);
      return;
    }

    // Parse proxy URL
    final uri = Uri.tryParse(proxy);
    if (uri == null) {
      throw 'inbound proxy is not valid.';
    }

    // Configure web proxy
    await Process.run("networksetup", [
      "-setwebproxy",
      "wi-fi",
      uri.host,
      uri.port.toString(),
    ]);

    // Configure SOCKS proxy
    await Process.run("networksetup", [
      "-setsocksfirewallproxy",
      "wi-fi",
      uri.host,
      uri.port.toString(),
    ]);
  }

  /// Configures system proxy settings on Windows via registry and netsh.
  ///
  /// [proxy] is the proxy URL (e.g., 'socks://127.0.0.1:10808').
  /// Pass an empty string to disable the proxy.
  ///
  /// This method:
  /// - Modifies Internet Settings registry
  /// - Configures WinHTTP proxy
  /// - Sets environment variables for http_proxy and https_proxy
  Future<void> _setWindowsSystemProxy(String proxy) async {
    // Enable/disable proxy in registry
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      '/v',
      'ProxyEnable',
      '/t',
      'REG_DWORD',
      '/d',
      proxy.isEmpty ? '0' : '1',
      '/f',
    ]);

    if (proxy.isNotEmpty) {
      // Set proxy server address in registry
      await Process.run('reg', [
        'add',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyServer',
        '/t',
        'REG_SZ',
        '/d',
        proxy,
        '/f',
      ]);

      // Configure WinHTTP proxy (for system services)
      await Process.run('netsh', [
        'winhttp',
        'set',
        'proxy',
        'proxy-server="$proxy"',
        'bypass-list="*.local;<local>"',
      ]);
    } else {
      // Reset WinHTTP proxy
      await Process.run('netsh', ['winhttp', 'reset', 'proxy']);
    }

    // Set environment variables for applications
    await Process.run('setx', ['http_proxy', proxy]);
    await Process.run('setx', ['https_proxy', proxy]);

    // Set session-level environment variables
    await Process.run('powershell', [
      '-Command',
      '[System.Environment]::SetEnvironmentVariable("http_proxy","$proxy")',
    ]);
    await Process.run('powershell', [
      '-Command',
      '[System.Environment]::SetEnvironmentVariable("https_proxy","$proxy")',
    ]);
  }

  /// Configures system proxy settings on Linux using gsettings (GNOME).
  ///
  /// [proxy] is the proxy URL (e.g., 'socks://127.0.0.1:10808').
  /// Pass an empty string to disable the proxy.
  ///
  /// Note: This currently only supports GNOME-based desktop environments.
  /// For other DEs, additional implementation may be needed.
  Future<void> _setLinuxSystemProxy(String proxy) async {
    // Use gsettings for GNOME-based desktops
    const schema = 'org.gnome.system.proxy';

    if (proxy.isEmpty) {
      // Disable proxy
      await Process.run('gsettings', ['set', schema, 'mode', 'none']);
      return;
    }

    // Parse proxy URL
    final uri = Uri.tryParse(proxy);
    if (uri == null) {
      throw 'inbound proxy is not valid.';
    }

    // Enable manual proxy mode
    await Process.run('gsettings', ['set', schema, 'mode', 'manual']);

    // Configure HTTP proxy
    await Process.run('gsettings', ['set', '$schema.http', 'host', uri.host]);
    await Process.run('gsettings', [
      'set',
      '$schema.http',
      'port',
      uri.port.toString(),
    ]);

    // Configure SOCKS proxy if scheme is 'socks'
    if (uri.scheme == 'socks') {
      await Process.run('gsettings', [
        'set',
        '$schema.socks',
        'host',
        uri.host,
      ]);
      await Process.run('gsettings', [
        'set',
        '$schema.socks',
        'port',
        uri.port.toString(),
      ]);
    }
  }

  /// Checks if a string is a domain name (not an IP address).
  ///
  /// Returns true if the address is a domain, false if it's an IP address.
  bool _isDomain(String address) {
    if (address.isEmpty) return false;
    
    // Check if it's an IPv4 address
    final ipv4Pattern = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    if (ipv4Pattern.hasMatch(address)) {
      return false;
    }
    
    // Check if it's an IPv6 address (contains colons)
    if (address.contains(':')) {
      return false;
    }
    
    // If it's not an IP, it's likely a domain
    return true;
  }

  /// Updates the tun.json file with the domain from V2Ray config.
  ///
  /// [config] is the V2Ray JSON configuration string.
  /// If the config has a domain address, it adds it to tun.json DNS rules.
  /// If it has an IP address, it removes any existing domain rules.
  Future<void> _updateTunJsonDomain(String config) async {
    try {
      final xpath = await geResPath();
      if (xpath == null) return;

      final resourcesPath = Platform.isMacOS ? path.dirname(xpath) : xpath;
      final tunJsonPath = path.join(resourcesPath, 'tun.json');
      
      // Read tun.json
      final tunFile = File(tunJsonPath);
      if (!tunFile.existsSync()) {
        logListener('[TUN] tun.json not found');
        return;
      }
      
      final tunContent = await tunFile.readAsString();
      final tunConfig = jsonDecode(tunContent) as Map<String, dynamic>;
      
      // Parse V2Ray config to extract domain
      final v2rayConfig = jsonDecode(config) as Map<String, dynamic>;
      String? domain;
      
      // Extract address from outbound configuration
      final outbounds = v2rayConfig['outbounds'] as List<dynamic>?;
      if (outbounds != null && outbounds.isNotEmpty) {
        final proxyOutbound = outbounds.firstWhere(
          (o) => o['tag'] == 'proxy',
          orElse: () => outbounds[0],
        ) as Map<String, dynamic>;
        
        // Try different protocol structures
        final settings = proxyOutbound['settings'] as Map<String, dynamic>?;
        if (settings != null) {
          // For vless, vmess, trojan protocols
          final vnext = settings['vnext'] as List<dynamic>?;
          if (vnext != null && vnext.isNotEmpty) {
            final server = vnext[0] as Map<String, dynamic>;
            final address = server['address'] as String?;
            if (address != null && _isDomain(address)) {
              domain = address;
            }
          }
          
          // For shadowsocks, socks protocols
          final servers = settings['servers'] as List<dynamic>?;
          if (servers != null && servers.isNotEmpty) {
            final server = servers[0] as Map<String, dynamic>;
            final address = server['address'] as String?;
            if (address != null && _isDomain(address)) {
              domain = address;
            }
          }

          // For hysteria (and similar) protocols
          final address = settings['address'] as String?;
          if (address != null && _isDomain(address)) {
            domain = address;
          }
        }
      }
      
      // Update DNS rules in tun.json
      final dns = tunConfig['dns'] as Map<String, dynamic>?;
      if (dns != null) {
        final rules = dns['rules'] as List<dynamic>?;
        if (rules != null) {
          // Remove existing local_local domain rule if it exists
          rules.removeWhere((rule) {
            if (rule is Map<String, dynamic>) {
              return rule['server'] == 'local_local' && 
                     rule['domain'] != null;
            }
            return false;
          });
          
          // Add new domain rule if we have a domain
          if (domain != null) {
            rules.insert(0, {
              'server': 'local_local',
              'domain': [domain],
            });
            logListener('[TUN] Added domain to tun.json: $domain');
          } else {
            logListener('[TUN] No domain found, removed domain rule from tun.json');
          }
        }
      }

      // Also force the proxy server domain through direct outbound so TUN
      // does not loop when Linux process matching is unavailable.
      final route = tunConfig['route'] as Map<String, dynamic>?;
      final routeRules = route?['rules'] as List<dynamic>?;
      if (routeRules != null) {
        routeRules.removeWhere((rule) {
          if (rule is! Map<String, dynamic>) return false;
          return rule['outbound'] == 'direct' &&
              rule['domain'] is List &&
              rule.length <= 2 &&
              (rule['domain'] as List).isNotEmpty;
        });
        if (domain != null) {
          // Insert after process_name / sniff / hijack-dns bootstrap rules.
          var insertAt = 0;
          for (var i = 0; i < routeRules.length; i++) {
            final rule = routeRules[i];
            if (rule is Map<String, dynamic> &&
                (rule.containsKey('process_name') ||
                    rule['action'] == 'sniff' ||
                    rule['action'] == 'hijack-dns' ||
                    rule.containsKey('clash_mode'))) {
              insertAt = i + 1;
            }
          }
          routeRules.insert(insertAt, {
            'outbound': 'direct',
            'domain': [domain],
          });
        }
      }

      // Write updated config back to file
      final encoder = JsonEncoder.withIndent('  ');
      await tunFile.writeAsString(encoder.convert(tunConfig));
    } catch (e) {
      logListener('[TUN] Error updating tun.json: $e');
    }
  }

  /// Manages Windows TUN/VPN tunnel via Sing-Box.
  ///
  /// [proxy] determines whether to start or stop the tunnel.
  /// [config] is the V2Ray configuration to extract domain from.
  /// Pass an empty string to stop, or a proxy URL to start.
  Future<void> runWinTunnel(String proxy, {String? config}) async {
    if (proxy.isEmpty) {
      await _stopSingBox();
    } else {
      // Update tun.json with domain from config before starting sing-box
      if (config != null) {
        await _updateTunJsonDomain(config);
      }
      final started = await _runSingBox();
      if (!started) {
        throw Exception(
          'Failed to start elevated sing-box. Administrator approval is required for VPN mode.',
        );
      }
      // Allow time for TUN interface to initialize
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  /// Manages macOS TUN/VPN tunnel via Sing-Box.
  ///
  /// [proxy] determines whether to start or stop the tunnel.
  /// [sudoPassword] is required to grant necessary privileges for TUN device access.
  /// [config] is the V2Ray configuration to extract domain from.
  /// Pass an empty string for proxy to stop, or a proxy URL to start.
  Future<void> runMacTunnel(
    String proxy, {
    String? sudoPassword,
    String? config,
  }) async {
    if (proxy.isEmpty) {
      await _stopSingBox();
    } else {
      if (config != null) {
        await _updateTunJsonDomain(config);
      }
      await _runSingBox(sudoPassword: sudoPassword);
      // Allow time for TUN interface to initialize
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  /// Manages Linux TUN/VPN tunnel via Sing-Box.
  ///
  /// [proxy] determines whether to start or stop the tunnel.
  /// [sudoPassword] is required to grant necessary privileges for TUN device access.
  /// [config] is the V2Ray configuration to extract domain from.
  /// Pass an empty string for proxy to stop, or a proxy URL to start.
  Future<void> runLinuxTunnel(
    String proxy, {
    String? sudoPassword,
    String? config,
  }) async {
    if (proxy.isEmpty) {
      await _stopSingBox();
    } else {
      if (config != null) {
        await _updateTunJsonDomain(config);
      }
      await _runSingBox(sudoPassword: sudoPassword);
      // Allow time for TUN interface to initialize
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  /// Configures system-wide proxy settings for the current platform.
  ///
  /// [proxy] is the proxy URL (e.g., 'socks://127.0.0.1:10808').
  /// Pass an empty string to disable the system proxy.
  ///
  /// Supported protocols: http, https, socks
  ///
  /// Platform-specific behavior:
  /// - **Windows**: Modifies registry and WinHTTP settings
  /// - **macOS**: Uses networksetup for Wi-Fi interface
  /// - **Linux**: Uses gsettings (GNOME-based desktops)
  Future<void> setSystemProxy(String proxy) async {
    if (Platform.isMacOS) {
      await _setDarwinSystemProxy(proxy);
    } else if (Platform.isWindows) {
      _setWindowsSystemProxy(proxy);
    } else if (Platform.isLinux) {
      await _setLinuxSystemProxy(proxy);
    }
  }

  /// Starts the V2Ray/Xray service with the specified configuration.
  ///
  /// [config] is the JSON configuration string for Xray core.
  /// [connectionType] determines how the proxy connection is established:
  /// - [ConnectionType.proxy]: Direct proxy mode (application-level)
  /// - [ConnectionType.systemProxy]: System-wide proxy (default)
  /// - [ConnectionType.vpn]: VPN/TUN mode (requires elevated privileges)
  ///
  /// [sudoPassword] is required for Linux and macOS VPN mode to grant necessary privileges.
  ///
  /// **Important**: [ConnectionType.vpn] requires:
  /// - On Windows: a one-time UAC approval to start the elevated sing-box tunnel
  ///   (the Flutter UI itself does not need to run as administrator)
  /// - Root privileges (sudo password) on Unix-based systems (Linux/macOS)
  ///
  /// Example:
  /// ```dart
  /// await client.startV2Ray(
  ///   config: jsonConfig,
  ///   connectionType: ConnectionType.systemProxy,
  /// );
  /// ```
  Future<void> startV2Ray({
    required String config,
    ConnectionType connectionType = ConnectionType.systemProxy,
    String? sudoPassword,
  }) async {
    _connectionType = connectionType;
    const proxy = _proxyEndpoint;
    final xrayStarted = await _runXRay(config);
    if (!xrayStarted) {
      await stopV2Ray();
      throw Exception(
        'Failed to start Xray. Check server config (VLESS without TLS on a public IP requires a Host/SNI domain).',
      );
    }
    // Start status reporting only after proxy/tunnel is ready so UI does not
    // flip to "connected" before Windows UAC / sing-box elevation completes.
    try {
      if (connectionType == ConnectionType.systemProxy) {
        await setSystemProxy(proxy);
      } else if (connectionType == ConnectionType.vpn) {
        if (Platform.isLinux) {
          await runLinuxTunnel(
            proxy,
            sudoPassword: sudoPassword,
            config: config,
          );
        } else if (Platform.isMacOS) {
          await runMacTunnel(
            proxy,
            sudoPassword: sudoPassword,
            config: config,
          );
        } else {
          await runWinTunnel(proxy, config: config);
        }
      }
    } catch (e) {
      // Avoid leaving orphan xray processes after a failed tunnel start.
      await stopV2Ray();
      rethrow;
    }
    // Report connected once tunnel/proxy is ready, then start periodic stats.
    _connectionReadyAt = DateTime.now();
    statusListener.call(
      const V2rayStatus(state: ConnectionState.connected),
    );
    _startStatusTimer();
  }

  /// Stops the V2Ray/Xray service and cleans up resources.
  ///
  /// This method:
  /// - Terminates the Xray core process
  /// - Disables system proxy or VPN tunnel based on the active connection type
  /// - Cancels the status update timer
  /// - Sends a disconnected status update
  Future<void> stopV2Ray() async {
    // Disable first so any in-flight status ticks do not re-emit connected.
    _statusReportingEnabled = false;
    _statusTimer?.cancel();
    _statusTimer = null;
    _connectionReadyAt = null;

    await _stopXRay();
    if (_connectionType == ConnectionType.systemProxy) {
      await setSystemProxy('');
    } else if (_connectionType == ConnectionType.vpn) {
      if (Platform.isLinux) {
        await runLinuxTunnel('');
      } else if (Platform.isMacOS) {
        await runMacTunnel('');
      } else {
        await runWinTunnel('');
      }
    }
    statusListener.call(const V2rayStatus());
  }

  /// Parses delay measurement output from xray-knife tool.
  ///
  /// [output] is the raw output string from the xray-knife command.
  /// [type] specifies which delay measurement method was used.
  ///
  /// Returns the parsed delay in milliseconds, or -1 if parsing fails.
  int _getDelayFromOutput(String output, DelayType type) {
    switch (type) {
      case DelayType.http:
        {
          // Extract HTTP delay from "Real Delay: XXms" format
          final delayString = RegExp(
            r'Real Delay\: (\-)?\d*ms',
          ).stringMatch(output);
          if (delayString == null) return -1;
          return int.tryParse(
                delayString.substring(12, delayString.length - 2),
              ) ??
              -1;
        }
      case DelayType.tcp:
        {
          // Extract TCP delay from "Established TCP connection in XXms" format
          final delayString = RegExp(
            r'Established TCP connection in (\-)?\d*ms',
          ).stringMatch(output);
          if (delayString == null) return -1;
          return int.tryParse(
                delayString.substring(30, delayString.length - 2),
              ) ??
              -1;
        }
    }
  }

  /// Measures the network delay to a V2Ray server using the specified method.
  ///
  /// [url] is the V2Ray/Xray server configuration URL.
  /// [type] specifies the measurement method (default: [DelayType.tcp]).
  ///
  /// Returns the delay in milliseconds, or -1 if measurement fails.
  Future<int> getServerDelay({
    required String url,
    DelayType type = DelayType.http,
  }) {
    return _runServerDelay(url: url, type: type);
  }

  Future<int> _runServerDelay({
    required String url,
    required DelayType type,
  }) async {
    final xraypath = await geResPath();
    if (xraypath == null) return -1;

    var knife = path.join(xraypath, 'xray-knife');
    if (Platform.isWindows && !knife.toLowerCase().endsWith('.exe')) {
      knife = '$knife.exe';
    }

    // xray-knife uses different subcommands for HTTP vs TCP delay:
    //   http: `xray-knife http -c <url>`
    //   tcp:  `xray-knife net tcp -c <url>`
    final args = type == DelayType.tcp
        ? ['net', type.name, '-c', url]
        : [type.name, '-c', url];

    Process? process;
    try {
      process = await Process.start(knife, args);
      if (Platform.isWindows) {
        WindowsJobObject.instance.assignProcess(process);
      }
      final output = StringBuffer();
      process.stdout.transform(utf8.decoder).listen(output.write);
      process.stderr.transform(utf8.decoder).listen(output.write);

      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          try {
            process?.kill(ProcessSignal.sigkill);
          } catch (_) {}
          return -1;
        },
      );

      if (exitCode < 0) return -1;
      return _getDelayFromOutput(output.toString(), type);
    } catch (e) {
      try {
        process?.kill(ProcessSignal.sigkill);
      } catch (_) {}
      logListener.call('[xray-knife] delay failed: $e');
      return -1;
    }
  }

  /// Returns version string of Xray core by running `xray --version`.
  Future<String> getXrayVersion() async {
    final xpath = await geResPath();
    if (xpath == null) return '';
    try {
      final exe = path.join(xpath, 'xray');
      final res = await Process.run(exe, ['--version']);
      final out = ('${res.stdout}${res.stderr}').trim().split('\n').first;
      return out;
    } catch (e) {
      return '';
    }
  }

  /// Returns version string of Sing-Box by running `sing-box version`.
  Future<String> getSingBoxVersion() async {
    final xpath = await geResPath();
    if (xpath == null) return '';
    try {
      final exe = path.join(xpath, 'sing-box');
      final res = await Process.run(exe, ['version']);
      final out = ('${res.stdout}${res.stderr}').trim().split('\n').first;
      return out;
    } catch (e) {
      return '';
    }
  }
}
