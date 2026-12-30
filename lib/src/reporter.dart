import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http_parser/http_parser.dart';

final _ingestionEndpoint = Uri.https(
  'zerobugs-api-production.up.railway.app',
  '/api/reports',
);
const _maxFileBytes = 10 * 1024 * 1024;
const _maxFieldBytes = 5 * 1024 * 1024;
const _maxReportBytes = 20 * 1024 * 1024;
const _maxFilesPerKind = 10;
final _emailPattern = RegExp(
  r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
);
final _tokenPattern = RegExp(r'^[!-~]+$');
final _codePattern = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

/// Checks the same optional email syntax used by ingestion.
bool isValidReportEmail(String input) {
  final email = input.trim();
  return email.isEmpty ||
      (email.length <= 191 && _emailPattern.hasMatch(email));
}

/// Returns a read-only view of the screenshot for the feedback presenter.
Uint8List screenshotPreviewBytes(BuglessScreenshot screenshot) =>
    screenshot._file.bytes.asUnmodifiableView();

/// The category assigned to a report when it is submitted.
enum BuglessReportType {
  /// An incorrect or unexpected app behavior.
  bug,

  /// A request for an improvement.
  suggestion,

  /// A request for help.
  question,
}

/// An immutable screenshot encoded as PNG or JPEG.
final class BuglessScreenshot {
  BuglessScreenshot._(this._file);

  /// Copies a PNG image for upload.
  factory BuglessScreenshot.png(Uint8List bytes) {
    const signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    if (bytes.length < signature.length ||
        !Iterable<int>.generate(
          signature.length,
        ).every((index) => bytes[index] == signature[index])) {
      throw const BuglessException._(
        'unsupported_file_type',
        'Use a PNG image.',
      );
    }
    return BuglessScreenshot._(
      _ReportFile('screenshot.png', 'image/png', bytes),
    );
  }

  /// Copies a JPEG image for upload.
  factory BuglessScreenshot.jpeg(Uint8List bytes) {
    if (bytes.length < 8 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9) {
      throw const BuglessException._(
        'unsupported_file_type',
        'Use a JPEG image.',
      );
    }
    return BuglessScreenshot._(
      _ReportFile('screenshot.jpg', 'image/jpeg', bytes),
    );
  }

  final _ReportFile _file;
}

/// An immutable text or JSON file supplied by the app.
final class BuglessAttachment {
  BuglessAttachment._(this._file);

  /// Creates a UTF-8 plain text attachment with the given base filename.
  factory BuglessAttachment.text(String filename, String content) {
    return BuglessAttachment._(
      _ReportFile(filename, 'text/plain', utf8.encode(content)),
    );
  }

  /// Creates a JSON attachment from a JSON-encodable value.
  factory BuglessAttachment.json(String filename, Object? value) {
    final String encoded;
    try {
      encoded = jsonEncode(value);
    } on JsonUnsupportedObjectError {
      throw const BuglessException._(
        'invalid_request',
        'Provide a JSON-encodable attachment value.',
      );
    }
    return BuglessAttachment._(
      _ReportFile(filename, 'application/json', utf8.encode(encoded)),
    );
  }

  final _ReportFile _file;
}

final class _ReportFile {
  _ReportFile(this.filename, this.mimeType, Uint8List bytes)
    : bytes = _copy(bytes) {
    if (filename.trim().isEmpty ||
        filename == '.' ||
        filename == '..' ||
        filename.contains('/') ||
        filename.contains('\\') ||
        filename.codeUnits.any((unit) => unit < 0x20 || unit == 0x7f)) {
      throw const BuglessException._(
        'invalid_request',
        'Use a valid base filename.',
      );
    }
  }

  final String filename;
  final String mimeType;
  final Uint8List bytes;

  static Uint8List _copy(Uint8List bytes) {
    if (bytes.lengthInBytes >= _maxFileBytes) {
      throw const BuglessException._(
        'payload_too_large',
        'Keep each file under 10 MiB.',
      );
    }
    return Uint8List.fromList(bytes);
  }

  http.MultipartFile multipart(String field) => http.MultipartFile.fromBytes(
    field,
    bytes,
    filename: filename,
    contentType: MediaType.parse(mimeType),
  );
}

// The server scopes each UUID to the authenticated project.
String _submissionKey() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// A snapshot of feedback and any context that the app chooses to include.
/// Reuse this instance to retry an unconfirmed submission to the same project.
final class BuglessReport {
  ({String key, DateTime started})? _pending;

  /// Creates a report, copying the supplied collections.
  BuglessReport({
    required this.description,
    this.type = BuglessReportType.bug,
    this.email,
    this.appVersion,
    this.osVersion,
    this.deviceInfo,
    Map<String, String> attributes = const {},
    List<BuglessScreenshot> screenshots = const [],
    List<BuglessAttachment> attachments = const [],
  }) : attributes = Map.unmodifiable(attributes),
       screenshots = List.unmodifiable(screenshots),
       attachments = List.unmodifiable(attachments);

  /// The reporter's description, up to 2,500 UTF-16 code units after trimming.
  final String description;

  /// The feedback category.
  final BuglessReportType type;

  /// The optional contact email. Blank input is treated as anonymous.
  final String? email;

  /// An optional app version and build label, up to 50 characters.
  final String? appVersion;

  /// An optional OS version label, up to 50 characters.
  final String? osVersion;

  /// An optional device model label, up to 191 characters.
  final String? deviceInfo;

  /// Optional custom reporter context. Add handles here when appropriate.
  final Map<String, String> attributes;

  /// Up to ten explicitly chosen screenshots.
  final List<BuglessScreenshot> screenshots;

  /// Up to ten explicitly chosen text or JSON attachments.
  final List<BuglessAttachment> attachments;
}

/// An actionable report setup, validation, transport, or HTTP failure.
final class BuglessException implements Exception {
  const BuglessException._(this.code, this.message, {this.statusCode});

  /// A machine-readable SDK or server error code.
  final String code;

  /// A displayable message that omits credentials and report contents.
  final String message;

  /// The HTTP status code when one was received.
  final int? statusCode;

  @override
  String toString() => 'BuglessException($code): $message';
}

/// Sends feedback for one Bugless project on Android or iOS.
final class BuglessReporter {
  /// Configures the reporter with the project's SDK token.
  BuglessReporter({required String sdkToken}) : _sdkToken = sdkToken.trim() {
    if (!_tokenPattern.hasMatch(_sdkToken)) {
      throw const BuglessException._(
        'invalid_sdk_token',
        'Configure a valid Bugless project SDK token.',
      );
    }
  }

  final String _sdkToken;

  /// Sends a report once and returns its server-assigned ID.
  ///
  /// Throws [BuglessException] if the report cannot be confirmed. Retry with
  /// the same [report] within seven days. Construct a new report for edits
  /// or a separate submission. Success clears the pending request key.
  Future<String> submit(BuglessReport report) async {
    final platform = switch (Platform.operatingSystem) {
      'android' => 'android',
      'ios' => 'ios',
      _ =>
        throw const BuglessException._(
          'unsupported_platform',
          'Submit Bugless feedback from Android or iOS.',
        ),
    };
    return sendReport(
      endpoint: _ingestionEndpoint,
      sdkToken: _sdkToken,
      platform: platform,
      report: report,
    );
  }
}

/// Sends a submission to the internal endpoint or a loopback endpoint in tests.
Future<String> sendReport({
  required Uri endpoint,
  required String sdkToken,
  required String platform,
  required BuglessReport report,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final request = _buildRequest(endpoint, sdkToken, platform, report);
  final pending =
      report._pending ??= (key: _submissionKey(), started: DateTime.now());
  if (DateTime.now().difference(pending.started) >= const Duration(days: 7)) {
    throw const BuglessException._(
      'idempotency_result_expired',
      'The retry window has closed. Check for the original report before sending a new one.',
    );
  }
  request.headers['Idempotency-Key'] = pending.key;
  final client = IOClient(HttpClient());
  try {
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    final id = _reportId(response);
    if (report._pending == pending) report._pending = null;
    return id;
  } on TimeoutException {
    throw const BuglessException._(
      'timeout',
      'The report timed out. Check your connection before trying again.',
    );
  } on IOException {
    throw _networkFailure;
  } on http.ClientException {
    throw _networkFailure;
  } finally {
    client.close();
  }
}

const _networkFailure = BuglessException._(
  'network_error',
  'Could not reach Bugless. Check your internet connection.',
);

http.MultipartRequest _buildRequest(
  Uri endpoint,
  String sdkToken,
  String platform,
  BuglessReport report,
) {
  final description = report.description.trim();
  if (description.isEmpty || description.length > 2500) {
    throw const BuglessException._(
      'invalid_request',
      'Enter a description between 1 and 2,500 characters.',
    );
  }

  final email = report.email?.trim() ?? '';
  if (!isValidReportEmail(email)) {
    throw const BuglessException._(
      'invalid_request',
      'Enter a valid email address.',
    );
  }

  if (report.screenshots.length > _maxFilesPerKind ||
      report.attachments.length > _maxFilesPerKind) {
    throw const BuglessException._(
      'payload_too_large',
      'Include up to 10 screenshots and 10 attachments.',
    );
  }

  final fields = <String, String>{
    'description': description,
    'report_type': report.type.name,
    'platform': platform,
    if (email.isNotEmpty) 'user_email': email,
    if (report.appVersion case final version?)
      'app_version': _metadata(version, 'app version', 50),
    if (report.osVersion case final version?)
      'os_version': _metadata(version, 'OS version', 50),
    if (report.deviceInfo case final device?)
      'device_info': _metadata(device, 'device model', 191),
    if (report.attributes.isNotEmpty)
      'user_attributes': jsonEncode(report.attributes),
  };
  if (fields.values.any(
    (value) => utf8.encode(value).length >= _maxFieldBytes,
  )) {
    throw const BuglessException._(
      'payload_too_large',
      'Keep each report field under 5 MiB.',
    );
  }

  final request =
      http.MultipartRequest('POST', endpoint)
        ..followRedirects = false
        ..headers['X-ZeroBugs-Project-Key'] = sdkToken
        ..fields.addAll(fields)
        ..files.addAll([
          for (final screenshot in report.screenshots)
            screenshot._file.multipart('screenshots'),
          for (final attachment in report.attachments)
            attachment._file.multipart('attachments'),
        ]);
  if (request.contentLength > _maxReportBytes) {
    throw const BuglessException._(
      'payload_too_large',
      'Keep the complete report within 20 MiB.',
    );
  }
  return request;
}

String _metadata(String value, String label, int maxLength) {
  if (value.runes.length > maxLength || value.contains('\u0000')) {
    throw BuglessException._(
      'invalid_request',
      'Provide a valid $label of up to $maxLength characters.',
    );
  }
  return value;
}

String _reportId(http.Response response) {
  Object? payload;
  try {
    payload = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    // A proxy or availability failure may return a non-JSON body.
  }

  final status = response.statusCode;
  if (payload case {'reportId': final String id}
      when status == HttpStatus.created &&
          id.length <= 19 &&
          RegExp(r'^[1-9][0-9]*$').hasMatch(id) &&
          int.tryParse(id) != null) {
    return id;
  }

  final serverCode = payload is Map ? payload['code'] : null;
  final (fallback, message) = switch (status) {
    HttpStatus.badRequest => (
      'invalid_request',
      'Review the report details and try again.',
    ),
    HttpStatus.forbidden when serverCode == 'tenant_suspended' => (
      'tenant_suspended',
      'This Bugless organization is suspended. Contact its administrator.',
    ),
    HttpStatus.forbidden => (
      'project_key_invalid',
      'Check that the Bugless project SDK token is active.',
    ),
    HttpStatus.requestEntityTooLarge => (
      'payload_too_large',
      'Reduce the number or size of report files.',
    ),
    HttpStatus.unsupportedMediaType => (
      'unsupported_file_type',
      'Use supported screenshot and attachment formats.',
    ),
    HttpStatus.tooManyRequests when serverCode == 'rate_limited' => (
      'rate_limited',
      'Too many reports were submitted. Wait before trying again.',
    ),
    HttpStatus.tooManyRequests when serverCode == 'storage_quota_exceeded' => (
      'storage_quota_exceeded',
      'The organization has reached its storage quota. Try submitting without files.',
    ),
    HttpStatus.tooManyRequests when serverCode == 'report_quota_exceeded' => (
      'report_quota_exceeded',
      'The organization has reached its report quota. Contact its administrator.',
    ),
    HttpStatus.tooManyRequests => (
      'rate_limited',
      'Too many reports were submitted. Wait before trying again.',
    ),
    >= 500 => (
      'server_error',
      'Bugless could not process the report. Try again later.',
    ),
    _ => ('unexpected_response', 'Bugless did not confirm the report.'),
  };
  final code =
      serverCode is String && _codePattern.hasMatch(serverCode)
          ? serverCode
          : fallback;
  throw BuglessException._(code, message, statusCode: status);
}
