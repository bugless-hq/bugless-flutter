# Bugless for Flutter

Submit feedback to Bugless from Flutter apps running on Android and iOS. The SDK uses Dart
HTTP and includes a Flutter plugin for automatic device triggers. Use Flutter 3.29 or later.

## Install

Add the public Git dependency to your Flutter app's `pubspec.yaml` and pin
the release tag.

```yaml
dependencies:
  zerobugs:
    git:
      url: https://github.com/bugless-hq/0bugs-flutter.git
      ref: v0.1.0
```

Run `flutter pub get`. On Android, declare internet permission inside
`<manifest>` in `android/app/src/main/AndroidManifest.xml` so release builds
can send reports.

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

## Send feedback

Use the SDK presenter from a feedback action in a Flutter app.

```dart
import 'package:zerobugs/feedback.dart';
import 'package:zerobugs/zerobugs.dart';

final reporter = ZeroBugsReporter(
  sdkToken: const String.fromEnvironment('ZEROBUGS_SDK_TOKEN'),
);

final reportId = await showZeroBugsFeedback(
  context,
  reporter: reporter,
  appName: 'My app',
);
```

The compact selector opens a category-specific form. The reporter can add an
email or submit anonymously. On failure, the form keeps the draft and files so
the reporter can retry. The presenter returns the ID after the reporter taps
**Understood**. It returns null on other dismissal.

Pass `initialEmail` or `initialDescription` to prefill the form. Provide
`screenshots` to display preview images and `attachments` to include text or
JSON files. The optional `captureScreenshot` callback runs before the sheet
opens. The example captures the Flutter host widget with a `RepaintBoundary`.
Hosts select which surface to capture and should exclude sensitive content.
The presenter uses English copy and the host's light or dark appearance,
and supports an optional `accentColor`.

### Automatic triggers

Create a `ZeroBugsTriggerController` in the state that owns your app's feedback
entry. Start it with a mounted context below a navigator and dispose of it
with that state. Use one started controller per Flutter engine.

```dart
final controller = ZeroBugsTriggerController(
  reporter: reporter,
  appName: 'My app',
  mode: ZeroBugsTriggerMode.shake,
);

// Call after the host is mounted.
await controller.start(context);

// A normal in-app button can always call this.
await controller.open();

// A host can change its configured mode at runtime.
await controller.setMode(ZeroBugsTriggerMode.screenshot);

// Call when disposing the host.
controller.dispose();
```

`shake` listens for foreground motion. `screenshot` listens for the OS event.
`manual` keeps programmatic opening with no device listener. The selector
shows one localized switch for a supported automatic mode. Each mode starts
enabled and keeps its own app-local preference across relaunch. The switch
follows the host locale with English fallback across the 20 iOS catalog
locales, including Brazilian Portuguese. An unsupported trigger has no switch
and the programmatic button still works.

On iOS, shake requires an accelerometer and a host usage description.

```xml
<key>NSMotionUsageDescription</key>
<string>Detect a shake to open the feedback form.</string>
```

iOS receives screenshot notices from UIKit. Android uses its screen-capture
callback on Android 14 and later, and the Android plugin declares the
install-time permission for that callback. Android shake requires an
accelerometer. The screenshot event contains no screenshot bytes. Automatic
screenshot opening skips the optional host capture callback. Foreground
motion samples are used locally to detect a shake.

### Direct submission

Use the existing transport API for a custom reporting experience. It returns
the report ID and throws `ZeroBugsException` with a code and displayable
message when confirmation fails. A connection failure or timeout can occur
after the server has accepted a report.

```dart
import 'package:zerobugs/zerobugs.dart';

final reporter = ZeroBugsReporter(
  sdkToken: const String.fromEnvironment('ZEROBUGS_SDK_TOKEN'),
);

Future<String> sendFeedback(String description, {String? email}) {
  return reporter.submit(
    ZeroBugsReport(description: description, email: email),
  );
}
```

The email is optional. You can set a report category, app version, OS version,
device model, or an attribute such as a user handle. The SDK chooses the
platform from the running device. Attach explicitly selected PNG or JPEG
screenshots, plain text, or JSON with `ZeroBugsScreenshot` and
`ZeroBugsAttachment`. Each report accepts up to ten screenshots and ten
attachments. Keep each file under 10 MiB and the full multipart body within
20 MiB. The app controls the content it sends, including any diagnostic data.
Review that content for sensitive information before adding it to a report.

## Example

The [example](example/lib/main.dart) opens the SDK feedback presenter from
a Flutter host, lets the host select its trigger mode, and supplies a capture of its own widget. Generate the Android and
iOS app scaffolding using your installed Flutter SDK.

```sh
git clone --branch v0.1.0 https://github.com/bugless-hq/0bugs-flutter.git
cd 0bugs-flutter/example
flutter create --empty --platforms=android,ios --project-name zerobugs_flutter_example .
flutter pub get
flutter run --dart-define=ZEROBUGS_SDK_TOKEN="$ZEROBUGS_SDK_TOKEN"
```

Set the `ZEROBUGS_SDK_TOKEN` shell variable before running the example. Add the
Android manifest permission above if you build the example for release.

To exercise the SDK on a simulator or emulator with synthetic data, run
`flutter run --target lib/loopback_smoke.dart` and tap **Send test report**.
The app displays the platform and confirmation from its loopback server.

## Local checks

```sh
flutter pub get --no-example
dart analyze lib test
dart test
```

Transport tests use loopback HTTP and synthetic data.

## License

[MIT](LICENSE).
