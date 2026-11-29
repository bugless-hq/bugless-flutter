# Changelog

## 0.2.0

- Renamed the Dart package to `bugless`, the main import to `package:bugless/bugless.dart`, and the feedback API to `Bugless` names.
- Renamed the Android plugin namespace and iOS pod to match the Dart package.
- Kept existing project SDK tokens, report ingestion, and app-local trigger preferences compatible.

## 0.1.0

- Added the Flutter feedback presenter and the token-only report submission API for Android and iOS.
- Added bug, suggestion, and question forms with optional contact email, PNG/JPEG screenshots, and text or JSON attachments.
- Added manual, shake, and screenshot triggers with separately saved preferences and localized selector controls.
- Added a sample app and synthetic loopback transport tests.
