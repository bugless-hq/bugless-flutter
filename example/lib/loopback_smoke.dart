import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:zerobugs/zerobugs.dart';

const _token = 'synthetic-sdk-token';
const _description = 'Synthetic Flutter runtime feedback';
const _reportId = '314';

/// Starts a runtime check that submits synthetic feedback to an in-app server.
void main() => runApp(const _SmokeApp());

class _SmokeApp extends StatefulWidget {
  const _SmokeApp();

  @override
  State<_SmokeApp> createState() => _SmokeAppState();
}

class _SmokeAppState extends State<_SmokeApp> {
  String? _result;

  @override
  void initState() {
    super.initState();
    if (const bool.fromEnvironment('ZEROBUGS_SMOKE_AUTORUN')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('ZeroBugs loopback smoke test')),
        body: Center(
          child:
              _result == null
                  ? FilledButton(
                    onPressed: _run,
                    child: const Text('Send test report'),
                  )
                  : Text(_result!),
        ),
      ),
    );
  }

  Future<void> _run() async {
    if (_result != null) return;
    setState(() => _result = 'Sending…');
    String result;
    try {
      result = 'PASS ${Platform.operatingSystem}: ${await _submit()}';
    } on Object {
      result = 'FAIL ${Platform.operatingSystem}';
    }
    debugPrint('ZEROBUGS_SMOKE $result');
    if (mounted) setState(() => _result = result);
  }
}

Future<String> _submit() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  try {
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final approved =
          request.method == 'POST' &&
          request.uri.path == '/api/reports' &&
          request.headers.value('x-zerobugs-project-key') == _token &&
          request.headers.contentType?.mimeType == 'multipart/form-data' &&
          body.contains(
            'name="platform"\r\n\r\n${Platform.operatingSystem}\r\n',
          ) &&
          body.contains('name="description"\r\n\r\n$_description\r\n') &&
          !body.contains('name="user_email"');
      request.response
        ..statusCode = approved ? HttpStatus.created : HttpStatus.badRequest
        ..write(
          approved ? '{"reportId":"$_reportId"}' : '{"code":"invalid_request"}',
        );
      await request.response.close();
    });
    final endpoint = Uri.parse('http://127.0.0.1:${server.port}/api/reports');
    final id = await HttpOverrides.runZoned(
      () => ZeroBugsReporter(
        sdkToken: _token,
      ).submit(ZeroBugsReport(description: _description)),
      createHttpClient: (_) => _LoopbackClient(client, endpoint),
    );
    if (id != _reportId) throw StateError('Unexpected report ID.');
    return id;
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

class _LoopbackClient implements HttpClient {
  _LoopbackClient(this._client, this._endpoint);

  final HttpClient _client;
  final Uri _endpoint;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (url.scheme != 'https' || url.path != '/api/reports') {
      throw StateError('Unexpected ingestion URL.');
    }
    return _client.openUrl(method, _endpoint);
  }

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
