import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'feedback.dart';
import 'reporter.dart';

/// The event the host app uses to open the feedback flow automatically.
enum ZeroBugsTriggerMode {
  /// Opens when the foreground device detects a shake.
  shake,

  /// Opens after the OS reports that the user took a screenshot.
  screenshot,

  /// Opens only when requested programmatically.
  manual,
}

/// Connects one host app's feedback presenter to native events and preferences.
///
/// Create the controller once, call [start] with a mounted context below the
/// app's navigator, and call [dispose] when its owner is disposed.
final class ZeroBugsTriggerController with WidgetsBindingObserver {
  /// Creates a controller with the selected [mode], initially manual by default.
  ///
  /// [reporter] submits feedback and [appName] appears in the selector title.
  /// [captureScreenshot] can capture the host before a manual or shake opening.
  ZeroBugsTriggerController({
    required ZeroBugsReporter reporter,
    required String appName,
    ZeroBugsTriggerMode mode = ZeroBugsTriggerMode.manual,
    Future<ZeroBugsScreenshot?> Function()? captureScreenshot,
  }) : _reporter = reporter,
       _appName = appName,
       _mode = mode,
       _captureScreenshot = captureScreenshot;

  static const _channel = MethodChannel('dev.zerobugs/feedback_triggers');
  static ZeroBugsTriggerController? _owner;
  static Future<void> _platformQueue = Future<void>.value();
  static int _nextRevision = 0;

  final ZeroBugsReporter _reporter;
  final String _appName;
  final Future<ZeroBugsScreenshot?> Function()? _captureScreenshot;
  final _preference = ValueNotifier<FeedbackTriggerPreference?>(null);
  BuildContext? _context;
  ZeroBugsTriggerMode _mode;
  int _revision = 0;
  bool _foreground = false;
  bool _disposed = false;
  Future<String?>? _flow;

  /// The host's currently selected trigger mode.
  ZeroBugsTriggerMode get mode => _mode;

  /// Connects the controller to the app's navigator and starts its listener.
  ///
  /// At most one controller may be started in a Flutter engine at a time.
  Future<void> start(BuildContext context) {
    if (_disposed) throw StateError('This feedback controller is disposed.');
    if (!context.mounted) return Future<void>.value();
    if (_owner != null && !identical(_owner, this)) {
      throw StateError('Stop the active ZeroBugs trigger controller first.');
    }
    _context = context;
    if (_owner != this) {
      _owner = this;
      WidgetsBinding.instance.addObserver(this);
      _channel.setMethodCallHandler(_handleSignal);
    }
    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    return _configure();
  }

  /// Selects an event source and restores that mode's own saved preference.
  Future<void> setMode(ZeroBugsTriggerMode mode) {
    if (_disposed) throw StateError('This feedback controller is disposed.');
    if (_mode == mode) return Future<void>.value();
    _mode = mode;
    _preference.value = null;
    return _configure();
  }

  /// Opens feedback programmatically, even with an automatic trigger disabled.
  ///
  /// Resolves with the report ID after acknowledgment, or null on dismissal
  /// or when the controller has no mounted host.
  Future<String?> open() => _present();

  /// Stops native events and detaches the current host context.
  ///
  /// Saved preferences remain available when [start] is called again.
  Future<void> stop() {
    if (_owner != this) return Future<void>.value();
    _context = null;
    _foreground = false;
    _revision = ++_nextRevision;
    _owner = null;
    _preference.value = null;
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    return _enqueue(() async {
      await _invoke('stop');
    });
  }

  /// Releases the trigger listener and prevents further use of this controller.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _observe(stop());
    final flow = _flow;
    if (flow == null) {
      _preference.dispose();
    } else {
      unawaited(
        flow.then<void>(
          (_) => _preference.dispose(),
          onError: (Object _, StackTrace __) => _preference.dispose(),
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    _observe(_configure());
  }

  bool get _attached =>
      !_disposed && _owner == this && (_context?.mounted ?? false);

  Future<void> _configure({bool? savedValue}) {
    if (!_attached) return Future<void>.value();
    final revision = _revision = ++_nextRevision;
    final mode = _mode.name;
    return _enqueue(() async {
      if (savedValue != null) {
        try {
          await _invoke('setEnabled', {'mode': mode, 'enabled': savedValue});
        } on PlatformException {
          if (_attached && revision == _revision) {
            final previous = _preference.value;
            if (previous?.mode == mode) {
              _preference.value = (mode: mode, enabled: !savedValue);
            }
          }
          rethrow;
        }
      }
      if (!_attached || revision != _revision) return;
      final result = await _invoke('configure', {
        'mode': mode,
        'revision': revision,
        'foreground': _foreground,
      });
      if (!_attached || revision != _revision) return;
      _preference.value = switch (result) {
        {'supported': true, 'enabled': final bool enabled} => (
          mode: mode,
          enabled: enabled,
        ),
        _ => null,
      };
    });
  }

  void _setEnabled(bool enabled) {
    final preference = _preference.value;
    if (!_attached || preference == null || preference.enabled == enabled) {
      return;
    }
    _preference.value = (mode: preference.mode, enabled: enabled);
    _observe(_configure(savedValue: enabled));
  }

  bool _mayHandle(int revision, String mode) =>
      _attached &&
      _foreground &&
      _revision == revision &&
      _mode.name == mode &&
      (_preference.value?.enabled ?? false);

  Future<void> _handleSignal(MethodCall call) async {
    if (call.method != 'trigger') return;
    if (call.arguments case {
      'revision': final int revision,
      'mode': final String mode,
    } when _mayHandle(revision, mode)) {
      _observe(
        _present(automaticMode: mode, revision: revision).then<void>((_) {}),
      );
    }
  }

  Future<String?> _present({String? automaticMode, int? revision}) async {
    final host = _context;
    if (!_attached || host == null || _flow != null) return null;

    bool canPresent() =>
        _attached &&
        (automaticMode == null
            ? _foreground
            : _mayHandle(revision!, automaticMode));

    if (!canPresent()) return null;
    final flow = presentZeroBugsFeedback(
      host,
      reporter: _reporter,
      appName: _appName,
      captureScreenshot:
          automaticMode == 'screenshot' ? null : _captureScreenshot,
      shouldPresent: canPresent,
      triggerPreference: _preference,
      onTriggerChanged: _setEnabled,
    );
    _flow = flow;
    try {
      return await flow;
    } finally {
      if (identical(_flow, flow)) _flow = null;
    }
  }

  static Future<void> _enqueue(Future<void> Function() action) {
    final result = _platformQueue.then((_) => action());
    _platformQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  static Future<Object?> _invoke(
    String method, [
    Map<String, Object>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<Object>(method, arguments);
    } on MissingPluginException {
      return null;
    }
  }

  static void _observe(Future<void> work) {
    unawaited(
      work.catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'ZeroBugs feedback triggers',
          ),
        );
      }),
    );
  }
}
