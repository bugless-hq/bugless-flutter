import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mime/mime.dart';
import 'package:test/test.dart';
import 'package:zerobugs/src/reporter.dart' show sendReport;
import 'package:zerobugs/zerobugs.dart';

const _token = 'synthetic-sdk-token';

TypeMatcher<ZeroBugsException> _failure(String code, {int? status}) =>
    isA<ZeroBugsException>()
        .having((error) => error.code, 'code', code)
        .having((error) => error.statusCode, 'statusCode', status);

void main() {
  test('requires a nonblank SDK token safe for use in the HTTP header', () {
    for (final token in ['', '  ', 'abc\nxyz', 'token with spaces', '🚫']) {
      expect(
        () => ZeroBugsReporter(sdkToken: token),
        throwsA(_failure('invalid_sdk_token')),
      );
    }
    expect(ZeroBugsReporter(sdkToken: ' $_token '), isA<ZeroBugsReporter>());
  });

  late HttpServer server;
  late Uri endpoint;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    endpoint = Uri.parse('http://127.0.0.1:${server.port}/api/reports');
  });
  tearDown(() => server.close(force: true));

  Future<String> submit(
    ZeroBugsReport report, {
    String platform = 'ios',
    Duration timeout = const Duration(seconds: 3),
  }) {
    return sendReport(
      endpoint: endpoint,
      sdkToken: _token,
      platform: platform,
      report: report,
      timeout: timeout,
    );
  }

  for (final platform in ['ios', 'android']) {
    test('sends user-triggered multipart feedback on $platform', () async {
      final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]);
      final originalPng = List<int>.of(png);
      final screenshot = ZeroBugsScreenshot.png(png);
      png[0] = 0;
      final attributes = {'handle': 'synthetic-reporter'};
      final report = ZeroBugsReport(
        description: '  Synthetic feedback 🧪  ',
        email: platform == 'ios' ? '  qa@example.test ' : '  ',
        type: ZeroBugsReportType.suggestion,
        appVersion: '1.0 (2)',
        osVersion: 'test OS',
        deviceInfo: 'test device',
        attributes: attributes,
        screenshots: [screenshot],
        attachments: [
          ZeroBugsAttachment.text('context.txt', 'text context'),
          ZeroBugsAttachment.json('event.json', {'tap': true}),
        ],
      );
      attributes.clear();

      final received = server.first.then((request) async {
        expect(request.method, 'POST');
        expect(request.uri.path, '/api/reports');
        expect(request.headers.value('x-zerobugs-project-key'), _token);
        expect(request.headers.value('authorization'), isNull);
        expect(request.headers.value('cookie'), isNull);
        final contentType = request.headers.contentType!;
        expect(contentType.mimeType, 'multipart/form-data');
        final parts =
            await MimeMultipartTransformer(
              contentType.parameters['boundary']!,
            ).bind(request).asyncMap((part) async {
              final data = await part.expand((chunk) => chunk).toList();
              return (
                disposition: part.headers['content-disposition']!,
                type: part.headers['content-type'],
                data: data,
              );
            }).toList();

        final fields = {
          for (final part in parts)
            if (!part.disposition.contains('filename='))
              part.disposition.split('"')[1]: utf8.decode(part.data),
        };
        expect(fields, {
          'description': 'Synthetic feedback 🧪',
          'report_type': 'suggestion',
          'platform': platform,
          if (platform == 'ios') 'user_email': 'qa@example.test',
          'app_version': '1.0 (2)',
          'os_version': 'test OS',
          'device_info': 'test device',
          'user_attributes': '{"handle":"synthetic-reporter"}',
        });
        final files = parts.where(
          (part) => part.disposition.contains('filename='),
        );
        expect(files.map((part) => part.disposition), [
          'form-data; name="screenshots"; filename="screenshot.png"',
          'form-data; name="attachments"; filename="context.txt"',
          'form-data; name="attachments"; filename="event.json"',
        ]);
        expect(files.map((part) => part.type), [
          'image/png',
          'text/plain',
          'application/json',
        ]);
        expect(files.first.data, originalPng);
        expect(utf8.decode(files.elementAt(1).data), 'text context');
        expect(jsonDecode(utf8.decode(files.last.data)), {'tap': true});
        request.response
          ..statusCode = 201
          ..write('{"reportId":"314"}');
        await request.response.close();
      });
      await Future.wait([
        received,
        expectLater(submit(report, platform: platform), completion('314')),
      ]);
    });
  }

  for (final (status, body, code) in [
    (400, '{"error":"Description is required"}', 'invalid_request'),
    (403, '{"code":"project_key_invalid"}', 'project_key_invalid'),
    (403, '{"code":"tenant_suspended"}', 'tenant_suspended'),
    (413, '{"code":"payload_too_large"}', 'payload_too_large'),
    (415, '{"code":"unsupported_file_type"}', 'unsupported_file_type'),
    (429, '{"code":"rate_limited"}', 'rate_limited'),
    (429, '{"code":"report_quota_exceeded"}', 'report_quota_exceeded'),
    (429, '{"code":"storage_quota_exceeded"}', 'storage_quota_exceeded'),
    (503, 'Proxy unavailable', 'server_error'),
    (201, '{"message":"missing ID"}', 'unexpected_response'),
  ]) {
    test('maps HTTP $status to $code', () async {
      final served = server.first.then((request) async {
        await request.drain<void>();
        request.response
          ..statusCode = status
          ..write(body);
        await request.response.close();
      });
      await Future.wait([
        served,
        expectLater(
          submit(ZeroBugsReport(description: 'test')),
          throwsA(_failure(code, status: status)),
        ),
      ]);
    });
  }

  test('does not follow redirects carrying the SDK token', () async {
    final redirected = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => redirected.close(force: true));
    var requests = 0;
    redirected.listen((request) async {
      requests++;
      await request.response.close();
    });
    final served = server.first.then((request) async {
      await request.drain<void>();
      request.response
        ..statusCode = HttpStatus.temporaryRedirect
        ..headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${redirected.port}/unexpected',
        );
      await request.response.close();
    });
    await Future.wait([
      served,
      expectLater(
        submit(ZeroBugsReport(description: 'test')),
        throwsA(_failure('unexpected_response', status: 307)),
      ),
    ]);
    expect(requests, 0);
  });

  test('reports timeouts without retrying the upload', () async {
    var requests = 0;
    final received = Completer<void>();
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      received.complete();
    });
    await expectLater(
      submit(
        ZeroBugsReport(description: 'test'),
        timeout: const Duration(milliseconds: 300),
      ),
      throwsA(_failure('timeout')),
    );
    expect(received.isCompleted, isTrue);
    expect(requests, 1);
  });

  test('reports transport errors without embedding application data', () async {
    await server.close(force: true);
    await expectLater(
      submit(ZeroBugsReport(description: 'private synthetic description')),
      throwsA(
        _failure('network_error')
            .having(
              (error) => error.toString(),
              'message',
              isNot(contains(_token)),
            )
            .having(
              (error) => error.toString(),
              'message',
              isNot(contains('private synthetic description')),
            ),
      ),
    );
  });

  test('validates inputs and multipart limits before connecting', () async {
    final attachment = ZeroBugsAttachment.text('context.txt', 'test');
    final large = ZeroBugsAttachment.text('large.txt', 'x' * (7 * 1024 * 1024));
    var requests = 0;
    server.listen((request) {
      requests++;
      request.response.close();
    });
    for (final (report, code) in [
      (ZeroBugsReport(description: '   '), 'invalid_request'),
      (ZeroBugsReport(description: 'x' * 2501), 'invalid_request'),
      (ZeroBugsReport(description: 'test', email: 'x'), 'invalid_request'),
      (
        ZeroBugsReport(description: 'test', appVersion: 'x' * 51),
        'invalid_request',
      ),
      (
        ZeroBugsReport(
          description: 'test',
          attachments: List.filled(11, attachment),
        ),
        'payload_too_large',
      ),
      (
        ZeroBugsReport(description: 'test', attachments: [large, large, large]),
        'payload_too_large',
      ),
    ]) {
      await expectLater(submit(report), throwsA(_failure(code)));
    }
    expect(
      () => ZeroBugsScreenshot.png(Uint8List(8)),
      throwsA(_failure('unsupported_file_type')),
    );
    expect(
      () => ZeroBugsAttachment.text('test.txt', 'x' * (10 * 1024 * 1024)),
      throwsA(_failure('payload_too_large')),
    );
    expect(
      () => ZeroBugsAttachment.text('../test.txt', 'text'),
      throwsA(_failure('invalid_request')),
    );
    expect(requests, 0);
  });
}
