/// Localized text for a supported trigger preference row.
typedef FeedbackTriggerStrings =
    ({String shake, String screenshot, String off});

/// Selects the host language, with a distinct Brazilian Portuguese variant.
FeedbackTriggerStrings feedbackTriggerStrings(
  String languageCode, {
  String? countryCode,
}) {
  final language = languageCode.toLowerCase();
  final key =
      language == 'pt' && countryCode?.toUpperCase() == 'BR'
          ? 'pt-BR'
          : language == 'iw'
          ? 'he'
          : language;
  return _translations[key] ?? _translations['en']!;
}

const _translations = <String, FeedbackTriggerStrings>{
  'ar': (
    shake: "هزّ هاتفك لإرسال ملاحظاتك",
    screenshot: "التقط لقطة شاشة لإرسال ملاحظاتك",
    off: "أوقفه لتعطيل هذه الميزة",
  ),
  'ca': (
    shake: "Sacseja el telèfon per enviar comentaris",
    screenshot: "Fes una captura de pantalla per enviar comentaris",
    off: "Desactiva-ho per inhabilitar-ho",
  ),
  'de': (
    shake: "Schüttle dein Handy, um Feedback zu senden",
    screenshot: "Mach einen Screenshot, um Feedback zu senden",
    off: "Zum Deaktivieren ausschalten",
  ),
  'en': (
    shake: "Shake your phone to send feedback",
    screenshot: "Take a screenshot to send feedback",
    off: "Turn off to disable",
  ),
  'es': (
    shake: "Agita el teléfono para enviar comentarios",
    screenshot: "Haz una captura de pantalla para enviar comentarios",
    off: "Desactívalo para inhabilitarlo",
  ),
  'fr': (
    shake: "Secouez votre téléphone pour envoyer un commentaire",
    screenshot: "Faites une capture d’écran pour envoyer un commentaire",
    off: "Désactivez cette option pour ne plus l’utiliser",
  ),
  'he': (
    shake: "נערו את הטלפון כדי לשלוח משוב",
    screenshot: "צלמו את המסך כדי לשלוח משוב",
    off: "כבו כדי להשבית",
  ),
  'it': (
    shake: "Scuoti il telefono per inviare un feedback",
    screenshot: "Fai uno screenshot per inviare un feedback",
    off: "Disattiva per non utilizzarlo",
  ),
  'ja': (
    shake: "スマートフォンを振ってフィードバックを送信",
    screenshot: "スクリーンショットを撮ってフィードバックを送信",
    off: "オフにすると無効になります",
  ),
  'ko': (
    shake: "휴대전화를 흔들어 의견 보내기",
    screenshot: "스크린샷을 찍어 의견 보내기",
    off: "끄면 비활성화됩니다",
  ),
  'nl': (
    shake: "Schud je telefoon om feedback te sturen",
    screenshot: "Maak een schermafbeelding om feedback te sturen",
    off: "Schakel uit om dit te deactiveren",
  ),
  'pl': (
    shake: "Potrząśnij telefonem, aby przesłać opinię",
    screenshot: "Zrób zrzut ekranu, aby przesłać opinię",
    off: "Wyłącz, aby dezaktywować",
  ),
  'pt': (
    shake: "Agita o telemóvel para enviar comentários",
    screenshot: "Faz uma captura de ecrã para enviar comentários",
    off: "Desativa para impedir esta função",
  ),
  'pt-BR': (
    shake: "Agite o celular para enviar comentários",
    screenshot: "Faça uma captura de tela para enviar comentários",
    off: "Desative para desabilitar",
  ),
  'ro': (
    shake: "Scutură telefonul pentru a trimite feedback",
    screenshot: "Fă o captură de ecran pentru a trimite feedback",
    off: "Dezactivează pentru a opri această funcție",
  ),
  'ru': (
    shake: "Встряхните телефон, чтобы отправить отзыв",
    screenshot: "Сделайте снимок экрана, чтобы отправить отзыв",
    off: "Выключите, чтобы отключить эту функцию",
  ),
  'th': (
    shake: "เขย่าโทรศัพท์เพื่อส่งความคิดเห็น",
    screenshot: "จับภาพหน้าจอเพื่อส่งความคิดเห็น",
    off: "ปิดเพื่อปิดใช้งาน",
  ),
  'tr': (
    shake: "Geri bildirim göndermek için telefonunuzu sallayın",
    screenshot: "Geri bildirim göndermek için ekran görüntüsü alın",
    off: "Devre dışı bırakmak için kapatın",
  ),
  'uk': (
    shake: "Струсіть телефон, щоб надіслати відгук",
    screenshot: "Зробіть знімок екрана, щоб надіслати відгук",
    off: "Вимкніть, щоб деактивувати",
  ),
  'vi': (
    shake: "Lắc điện thoại để gửi phản hồi",
    screenshot: "Chụp ảnh màn hình để gửi phản hồi",
    off: "Tắt để vô hiệu hóa",
  ),
};
