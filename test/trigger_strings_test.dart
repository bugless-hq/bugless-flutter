import 'package:test/test.dart';
import 'package:zerobugs/src/trigger_strings.dart';

void main() {
  test('matches the English trigger wording and falls back to English', () {
    final en = feedbackTriggerStrings('en');
    expect(en.shake, 'Shake your phone to send feedback');
    expect(en.screenshot, 'Take a screenshot to send feedback');
    expect(en.off, 'Turn off to disable');
    expect(feedbackTriggerStrings('zz'), en);
  });

  test('resolves a regional variant and the legacy Hebrew code', () {
    final pt = feedbackTriggerStrings('pt', countryCode: 'PT');
    final br = feedbackTriggerStrings('pt', countryCode: 'br');
    expect(br.screenshot, isNot(pt.screenshot));
    expect(feedbackTriggerStrings('iw'), feedbackTriggerStrings('he'));
  });

  test('has distinct localized titles in every reference language', () {
    final english = feedbackTriggerStrings('en');
    for (final code in [
      'ar',
      'ca',
      'de',
      'es',
      'fr',
      'he',
      'it',
      'ja',
      'ko',
      'nl',
      'pl',
      'pt',
      'ro',
      'ru',
      'th',
      'tr',
      'uk',
      'vi',
    ]) {
      final localized = feedbackTriggerStrings(code);
      expect(localized.shake, isNot(english.shake), reason: code);
      expect(localized.screenshot, isNot(localized.shake), reason: code);
      expect(localized.off, isNotEmpty, reason: code);
    }
  });
}
