import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:zerobugs/feedback.dart';
import 'package:zerobugs/zerobugs.dart';

/// Starts the host app for the ZeroBugs feedback presenter.
void main() => runApp(const FeedbackExample());

/// A minimal host app that presents the SDK feedback flow.
class FeedbackExample extends StatelessWidget {
  /// Creates the example app.
  const FeedbackExample({super.key});

  @override
  Widget build(BuildContext context) {
    return const CupertinoApp(
      title: 'ZeroBugs Flutter example',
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
  ZeroBugsTriggerController? _controller;
  ZeroBugsException? _setupError;
  var _mode = ZeroBugsTriggerMode.manual;

  @override
  void initState() {
    super.initState();
    try {
      _controller = ZeroBugsTriggerController(
        reporter: ZeroBugsReporter(
          sdkToken: const String.fromEnvironment('ZEROBUGS_SDK_TOKEN'),
        ),
        appName: 'ZeroBugs Flutter example',
        captureScreenshot: _captureHost,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_controller!.start(context));
      });
    } on ZeroBugsException catch (error) {
      _setupError = error;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _changeMode(ZeroBugsTriggerMode? mode) {
    if (mode == null) return;
    setState(() => _mode = mode);
    final controller = _controller;
    if (controller != null) unawaited(controller.setMode(mode));
  }

  Future<ZeroBugsScreenshot?> _captureHost() async {
    final boundary = _host.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes == null
          ? null
          : ZeroBugsScreenshot.png(bytes.buffer.asUint8List());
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
          middle: Text('ZeroBugs Flutter example'),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoSlidingSegmentedControl<ZeroBugsTriggerMode>(
                groupValue: _mode,
                onValueChanged: _changeMode,
                children: const {
                  ZeroBugsTriggerMode.shake: Text('Shake'),
                  ZeroBugsTriggerMode.screenshot: Text('Screenshot'),
                  ZeroBugsTriggerMode.manual: Text('Manual'),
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
