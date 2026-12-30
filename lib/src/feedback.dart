import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'reporter.dart';
import 'trigger_strings.dart';

/// Shows the type selector, report form, and confirmation for one feedback flow.
///
/// [appName] is the name shown in the selector. Pass an existing [reporter]
/// configured with the project's SDK token. [initialDescription] and
/// [initialEmail] prefill the form. [screenshots] are previewed and submitted
/// with [attachments]. The optional [captureScreenshot] callback runs before
/// presentation and can supply a screenshot of the host. If it fails, the
/// form still opens with the explicitly supplied screenshots.
///
/// The default [accentColor] is the adaptive system blue. The future resolves
/// to the confirmed report ID after Understood, or null on other dismissal.
Future<String?> showBuglessFeedback(
  BuildContext context, {
  required BuglessReporter reporter,
  required String appName,
  String initialDescription = '',
  String initialEmail = '',
  Color? accentColor,
  List<BuglessScreenshot> screenshots = const [],
  List<BuglessAttachment> attachments = const [],
  Future<BuglessScreenshot?> Function()? captureScreenshot,
}) => presentBuglessFeedback(
  context,
  reporter: reporter,
  appName: appName,
  initialDescription: initialDescription,
  initialEmail: initialEmail,
  accentColor: accentColor,
  screenshots: screenshots,
  attachments: attachments,
  captureScreenshot: captureScreenshot,
);

/// A single supported trigger's user-facing preference.
typedef FeedbackTriggerPreference = ({String mode, bool enabled});

bool _presentingFeedback = false;

/// Presents the shared flow with optional trigger state and a delayed-open guard.
Future<String?> presentBuglessFeedback(
  BuildContext context, {
  required BuglessReporter reporter,
  required String appName,
  String initialDescription = '',
  String initialEmail = '',
  Color? accentColor,
  List<BuglessScreenshot> screenshots = const [],
  List<BuglessAttachment> attachments = const [],
  Future<BuglessScreenshot?> Function()? captureScreenshot,
  bool Function()? shouldPresent,
  ValueListenable<FeedbackTriggerPreference?>? triggerPreference,
  ValueChanged<bool>? onTriggerChanged,
}) async {
  bool canPresent() => context.mounted && (shouldPresent?.call() ?? true);
  if (_presentingFeedback || !canPresent()) return null;
  _presentingFeedback = true;
  try {
    final screenshotSnapshot = List.of(screenshots);
    final attachmentSnapshot = List.of(attachments);
    if (captureScreenshot != null) {
      try {
        final captured = await captureScreenshot();
        if (captured != null) screenshotSnapshot.insert(0, captured);
      } catch (_) {
        // Optional capture may fail when the host surface cannot be rendered.
      }
    }
    if (!canPresent()) return null;

    final accent = accentColor ?? CupertinoColors.systemBlue;
    FocusScope.of(context).unfocus();
    await HapticFeedback.lightImpact();
    if (!canPresent()) return null;
    return await showCupertinoModalPopup<String>(
      context: context,
      semanticsDismissible: true,
      barrierColor: const Color(0x33000000),
      builder:
          (context) => _FeedbackSheet(
            reporter: reporter,
            appName: appName,
            initialDescription: initialDescription,
            initialEmail: initialEmail,
            accent: accent,
            screenshots: screenshotSnapshot,
            attachments: attachmentSnapshot,
            triggerPreference: triggerPreference,
            onTriggerChanged: onTriggerChanged,
          ),
    );
  } finally {
    _presentingFeedback = false;
  }
}

const _descriptionLimit = 2500;

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet({
    required this.reporter,
    required this.appName,
    required this.initialDescription,
    required this.initialEmail,
    required this.accent,
    required this.screenshots,
    required this.attachments,
    required this.triggerPreference,
    required this.onTriggerChanged,
  });

  final BuglessReporter reporter;
  final String appName;
  final String initialDescription;
  final String initialEmail;
  final Color accent;
  final List<BuglessScreenshot> screenshots;
  final List<BuglessAttachment> attachments;
  final ValueListenable<FeedbackTriggerPreference?>? triggerPreference;
  final ValueChanged<bool>? onTriggerChanged;

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  late final _email = TextEditingController(text: widget.initialEmail);
  late final _description = TextEditingController(
    text: _limitedDescription(widget.initialDescription),
  );
  final _descriptionFocus = FocusNode();
  BuglessReportType? _type;
  BuglessReport? _draft;
  bool _sending = false;
  String? _receipt;

  @override
  void dispose() {
    _email.dispose();
    _description.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  bool get _canSend =>
      !_sending &&
      _description.text.trim().isNotEmpty &&
      _description.text.length <= _descriptionLimit &&
      isValidReportEmail(_email.text);

  Future<void> _select(BuglessReportType type) async {
    setState(() => _type = type);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted && _receipt == null && !_sending) {
      _descriptionFocus.requestFocus();
    }
  }

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() => _sending = true);
    try {
      final reportId = await widget.reporter.submit(
        _draft ??= BuglessReport(
          description: _description.text,
          email: _email.text,
          type: _type!,
          screenshots: widget.screenshots,
          attachments: widget.attachments,
        ),
      );
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      setState(() => _receipt = reportId);
    } on BuglessException catch (error) {
      if (!mounted) return;
      final message = switch (error.statusCode) {
        final int status =>
          'The server returned error $status: ${error.message}',
        null => error.message,
      };
      setState(() => _sending = false);
      await showCupertinoDialog<void>(
        context: context,
        builder:
            (context) => _SubmissionAlert(
              message: message,
              palette: _Palette(context, widget.accent),
            ),
      );
    } finally {
      if (mounted && _sending) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _Palette(context, widget.accent);
    final safe = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300);
    final form = _type != null && _receipt == null;
    final fullyVisibleBottom = keyboard == 0 ? safe.bottom : 0.0;
    return CupertinoTheme(
      data: CupertinoTheme.of(context).copyWith(primaryColor: palette.accent),
      child: AnimatedPadding(
        duration: duration,
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(
          form ? 0 : 8,
          0,
          form ? 0 : 8,
          keyboard == 0 ? (form ? 0 : 8) : keyboard,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxHeight;
            final formHeight = (available - safe.top).clamp(0.0, available);
            return Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: AnimatedSize(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: ClipRRect(
                    borderRadius:
                        form
                            ? const BorderRadius.vertical(
                              top: Radius.circular(36),
                            )
                            : BorderRadius.circular(36),
                    child: ColoredBox(
                      color: form ? palette.background : palette.surface,
                      child: DefaultTextStyle(
                        style: _text(palette.primary, 17),
                        child: SizedBox(
                          width: double.infinity,
                          height: form ? formHeight.toDouble() : null,
                          child:
                              form
                                  ? _form(palette, fullyVisibleBottom)
                                  : ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: available * 0.75,
                                    ),
                                    child: SingleChildScrollView(
                                      padding: EdgeInsets.only(
                                        bottom: fullyVisibleBottom,
                                      ),
                                      child:
                                          _receipt == null
                                              ? _selector(palette)
                                              : _success(palette, _receipt!),
                                    ),
                                  ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _selector(_Palette palette) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Send feedback about ${widget.appName}',
            textAlign: TextAlign.center,
            style: _text(palette.primary, 20, FontWeight.w600),
          ),
        ),
        const SizedBox(height: 28),
        for (final type in BuglessReportType.values)
          Padding(
            padding: EdgeInsets.only(
              bottom: type == BuglessReportType.values.last ? 0 : 8,
            ),
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              color: palette.row,
              borderRadius: BorderRadius.circular(100),
              onPressed: () => _select(type),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      type.title,
                      style: _text(palette.primary, 17, FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 28,
                      child: Icon(
                        type.icon,
                        size: 19,
                        color: palette.categoryColor(type),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.triggerPreference case final preference?)
          ValueListenableBuilder<FeedbackTriggerPreference?>(
            valueListenable: preference,
            builder:
                (context, selected, _) =>
                    selected == null
                        ? const SizedBox.shrink()
                        : _TriggerPreferenceRow(
                          palette: palette,
                          preference: selected,
                          onChanged: widget.onTriggerChanged,
                        ),
          ),
      ],
    ),
  );

  Widget _form(_Palette palette, double bottom) => Column(
    children: [
      _toolbar(palette),
      Expanded(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _fieldLabel(palette, 'Email address'),
              const SizedBox(height: 2),
              Semantics(
                label: 'Email address',
                child: CupertinoTextField(
                  controller: _email,
                  onChanged: (_) => setState(() => _draft = null),
                  decoration: null,
                  padding: const EdgeInsets.only(bottom: 9),
                  style: _text(palette.primary, 17),
                  placeholderStyle: _text(palette.subtle, 17),
                  placeholder: 'Email address (optional)',
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                ),
              ),
              ColoredBox(
                color: palette.separator,
                child: const SizedBox(height: 1),
              ),
              const SizedBox(height: 20),
              _fieldLabel(palette, 'Description'),
              const SizedBox(height: 2),
              Semantics(
                label: 'Description',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 82),
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: CupertinoTextField(
                      controller: _description,
                      focusNode: _descriptionFocus,
                      onChanged: (_) => setState(() => _draft = null),
                      inputFormatters: [_descriptionFormatter],
                      decoration: null,
                      padding: EdgeInsets.zero,
                      style: _text(palette.primary, 17),
                      placeholderStyle: _text(palette.subtle, 17),
                      placeholder: _type!.prompt,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.newline,
                      maxLines: null,
                    ),
                  ),
                ),
              ),
              if (widget.screenshots.isNotEmpty) ...[
                const SizedBox(height: 20),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (
                        var index = 0;
                        index < widget.screenshots.length;
                        index++
                      )
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Semantics(
                            image: true,
                            label: 'Screenshot ${index + 1}',
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 450,
                                ),
                                child: Image.memory(
                                  screenshotPreviewBytes(
                                    widget.screenshots[index],
                                  ),
                                  width: 200,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const SizedBox(),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );

  Widget _toolbar(_Palette palette) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
    child: SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 66),
            child: Semantics(
              header: true,
              child: Text(
                _type!.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _text(palette.primary, 17, FontWeight.w600),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              label: 'Close',
              button: true,
              child: _ToolbarControl(
                child: CupertinoButton(
                  minSize: 44,
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.of(context).pop(),
                  color: palette.toolbarSurface,
                  borderRadius: BorderRadius.circular(40),
                  child: ExcludeSemantics(
                    child: Icon(
                      CupertinoIcons.multiply,
                      size: 26,
                      color: palette.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _ToolbarControl(
              child: CupertinoButton(
                minSize: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onPressed: _canSend ? _send : null,
                color: palette.accent.withValues(alpha: 0.8),
                disabledColor: palette.toolbarDisabled,
                borderRadius: BorderRadius.circular(40),
                child:
                    _sending
                        ? Semantics(
                          liveRegion: true,
                          label: 'Sending report…',
                          child: const CupertinoActivityIndicator(),
                        )
                        : Text(
                          'Send',
                          style: _text(
                            CupertinoColors.white,
                            17,
                            FontWeight.w600,
                          ),
                        ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _success(_Palette palette, String receipt) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: Icon(
            CupertinoIcons.check_mark_circled_solid,
            size: 76,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            'Report submitted',
            textAlign: TextAlign.center,
            style: _text(palette.primary, 22, FontWeight.bold),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Thanks for your report. We’ll stay in touch.',
          textAlign: TextAlign.center,
          style: _text(palette.secondary, 17),
        ),
        const SizedBox(height: 24),
        CupertinoButton(
          minSize: 48,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: palette.accent,
          borderRadius: BorderRadius.circular(35),
          onPressed: () => Navigator.of(context).pop(receipt),
          child: Text(
            'Understood',
            style: _text(palette.background, 17, FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _TriggerPreferenceRow extends StatelessWidget {
  const _TriggerPreferenceRow({
    required this.palette,
    required this.preference,
    this.onChanged,
  });

  final _Palette palette;
  final FeedbackTriggerPreference preference;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final strings = feedbackTriggerStrings(
      locale.languageCode,
      countryCode: locale.countryCode,
    );
    final title =
        preference.mode == 'shake' ? strings.shake : strings.screenshot;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          ColoredBox(
            color: palette.separator,
            child: const SizedBox(height: 1, width: double.infinity),
          ),
          const SizedBox(height: 12),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: _text(palette.primary, 17)),
                      const SizedBox(height: 2),
                      Text(strings.off, style: _text(palette.secondary, 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                CupertinoSwitch(
                  value: preference.enabled,
                  onChanged: onChanged,
                  activeTrackColor: palette.accent,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubmissionAlert extends StatelessWidget {
  const _SubmissionAlert({required this.message, required this.palette});

  final String message;
  final _Palette palette;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            namesRoute: true,
            label: 'Couldn’t send the report',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(32),
                boxShadow: const [
                  BoxShadow(color: Color(0x24000000), blurRadius: 32),
                ],
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Couldn’t send the report',
                              style: _text(
                                palette.primary,
                                17,
                                FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            message,
                            style: _text(
                              palette.secondary,
                              15,
                            ).copyWith(height: 1.32),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    CupertinoButton(
                      color: palette.toolbarDisabled,
                      minSize: 48,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      borderRadius: BorderRadius.circular(36),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'OK',
                        style: _text(palette.primary, 17, FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ToolbarControl extends StatelessWidget {
  const _ToolbarControl({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(44)),
      boxShadow: [
        BoxShadow(
          color: Color(0x18000000),
          blurRadius: 22,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: child,
  );
}

Widget _fieldLabel(_Palette palette, String label) =>
    ExcludeSemantics(child: Text(label, style: _text(palette.secondary, 15)));

TextStyle _text(
  Color color,
  double size, [
  FontWeight weight = FontWeight.w400,
]) => TextStyle(
  color: color,
  fontFamily: size >= 20 ? 'CupertinoSystemDisplay' : 'CupertinoSystemText',
  letterSpacing: size == 15 ? -0.23 : -0.41,
  fontSize: size,
  fontWeight: weight,
  decoration: TextDecoration.none,
);

final _descriptionFormatter = TextInputFormatter.withFunction(
  (previous, next) =>
      next.text.length <= _descriptionLimit || !next.composing.isCollapsed
          ? next
          : previous,
);

String _limitedDescription(String value) {
  if (value.length <= _descriptionLimit) return value;
  final last = value.codeUnitAt(_descriptionLimit - 1);
  final endsInSurrogate = last >= 0xd800 && last <= 0xdbff;
  return value.substring(
    0,
    endsInSurrogate ? _descriptionLimit - 1 : _descriptionLimit,
  );
}

class _Palette {
  _Palette(BuildContext context, Color accent)
    : background = CupertinoDynamicColor.resolve(
        CupertinoColors.systemBackground,
        context,
      ),
      surface = CupertinoDynamicColor.resolve(
        const CupertinoDynamicColor.withBrightness(
          color: Color(0xfff3f3f3),
          darkColor: Color(0xff1c1c1e),
        ),
        context,
      ),
      row = CupertinoDynamicColor.resolve(
        const CupertinoDynamicColor.withBrightness(
          color: Color(0xffe5e5e5),
          darkColor: Color(0xff2c2c2e),
        ),
        context,
      ),
      toolbarSurface = CupertinoDynamicColor.resolve(
        const CupertinoDynamicColor.withBrightness(
          color: CupertinoColors.white,
          darkColor: Color(0xff2c2c2e),
        ),
        context,
      ),
      toolbarDisabled = CupertinoDynamicColor.resolve(
        const CupertinoDynamicColor.withBrightness(
          color: Color(0xffcccccc),
          darkColor: Color(0xff3a3a3c),
        ),
        context,
      ),
      primary = CupertinoDynamicColor.resolve(CupertinoColors.label, context),
      secondary = CupertinoDynamicColor.resolve(
        CupertinoColors.secondaryLabel,
        context,
      ),
      subtle = CupertinoDynamicColor.resolve(
        CupertinoColors.tertiaryLabel,
        context,
      ),
      separator = CupertinoDynamicColor.resolve(
        CupertinoColors.separator,
        context,
      ),
      accent = CupertinoDynamicColor.resolve(accent, context),
      orange = CupertinoDynamicColor.resolve(
        CupertinoColors.systemOrange,
        context,
      ),
      green = CupertinoDynamicColor.resolve(
        CupertinoColors.systemGreen,
        context,
      ),
      blue = CupertinoDynamicColor.resolve(CupertinoColors.systemBlue, context);

  final Color background;
  final Color surface;
  final Color row;
  final Color toolbarSurface;
  final Color toolbarDisabled;
  final Color primary;
  final Color secondary;
  final Color subtle;
  final Color separator;
  final Color accent;
  final Color orange;
  final Color green;
  final Color blue;

  Color categoryColor(BuglessReportType type) => switch (type) {
    BuglessReportType.bug => orange,
    BuglessReportType.suggestion => green,
    BuglessReportType.question => blue,
  };
}

extension on BuglessReportType {
  String get title => switch (this) {
    BuglessReportType.bug => 'Report an issue',
    BuglessReportType.suggestion => 'Suggest a feature',
    BuglessReportType.question => 'Ask a question',
  };

  String get prompt => switch (this) {
    BuglessReportType.bug =>
      'Briefly explain the issue or what is not working.',
    BuglessReportType.suggestion =>
      'Briefly describe a feature you would like to see in the app.',
    BuglessReportType.question => 'Ask your question here.',
  };

  IconData get icon => switch (this) {
    BuglessReportType.bug => CupertinoIcons.exclamationmark_triangle_fill,
    BuglessReportType.suggestion => CupertinoIcons.lightbulb_fill,
    BuglessReportType.question => CupertinoIcons.question_circle_fill,
  };
}
