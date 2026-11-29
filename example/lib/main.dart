import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:bugless/feedback.dart';
import 'package:bugless/bugless.dart';

/// Starts the host app for the Bugless feedback presenter.
void main() => runApp(const FeedbackExample());

/// A minimal host app that presents the SDK feedback flow.
class FeedbackExample extends StatelessWidget {
  /// Creates the example app.
  const FeedbackExample({super.key});

  @override
  Widget build(BuildContext context) {
    return const CupertinoApp(
      title: 'Bugless Flutter example',
      home: _FeedbackPage(),
    );
  }
}

class _FeedbackPage extends StatefulWidget {
  const _FeedbackPage();

  @override
  State<_FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<_FeedbackPage> {
  final _host = GlobalKey();
  BuglessTriggerController? _controller;
  BuglessException? _setupError;
  var _mode = BuglessTriggerMode.manual;

  @override
  void initState() {
    super.initState();
    try {
      _controller = BuglessTriggerController(
        reporter: BuglessReporter(
          sdkToken: const String.fromEnvironment('ZEROBUGS_SDK_TOKEN'),
        ),
        appName: 'Bugless Flutter example',
        captureScreenshot: _captureHost,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_controller!.start(context));
      });
    } on BuglessException catch (error) {
      _setupError = error;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _changeMode(BuglessTriggerMode? mode) {
    if (mode == null) return;
    setState(() => _mode = mode);
    final controller = _controller;
    if (controller != null) unawaited(controller.setMode(mode));
  }

  Future<BuglessScreenshot?> _captureHost() async {
    final boundary = _host.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes == null
          ? null
          : BuglessScreenshot.png(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  Future<void> _openFeedback() async {
    if (_setupError case final error?) {
      await showCupertinoDialog<void>(
        context: context,
        builder:
            (context) => CupertinoAlertDialog(
              content: Text(error.message),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
      );
      return;
    }
    await _controller?.open();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: _host,
      child: CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(
          middle: Text('Bugless Flutter example'),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoSlidingSegmentedControl<BuglessTriggerMode>(
                groupValue: _mode,
                onValueChanged: _changeMode,
                children: const {
                  BuglessTriggerMode.shake: Text('Shake'),
                  BuglessTriggerMode.screenshot: Text('Screenshot'),
                  BuglessTriggerMode.manual: Text('Manual'),
                },
              ),
              const SizedBox(height: 20),
              CupertinoButton.filled(
                onPressed: _openFeedback,
                child: const Text('Send feedback'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
