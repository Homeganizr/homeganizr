import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/device/time_zones.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/form/trim_spaces.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../form_note.dart';
import '../password.dart';
import '../press_start.dart';
import '../server/server_line.dart';

/// What a note can be about. The time zone has no field of its own: its picker opens.
enum _Field { code, name, email, password, timeZone }

/// The field that a refusal of the server is about, by its code.
const _fieldOfCode = {
  'wrong_setup_code': _Field.code,
  'invalid_name': _Field.name,
  'invalid_email': _Field.email,
  'password_too_short': _Field.password,
  'invalid_time_zone': _Field.timeZone,
};

/// The first run of a server: whoever has its setup code sets up the household, as its owner. The router leaves this
/// screen when the household exists, for Now, or for sign-in when somebody else set it up.
///
/// The code and the password live in their fields until the request goes. They never enter a provider.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nodes = {
    for (final field in [_Field.code, _Field.name, _Field.email, _Field.password]) field: FocusNode(),
  };
  final _sending = OnceGuard();
  final _zoneRow = _OpenRow();
  final _languageRow = _OpenRow();
  late String _zone = ref.read(deviceTimeZonesProvider).current();

  /// The name that the device gave the zone, once the server has refused the current one.
  String? _reportedZone;
  FormNote<_Field>? _note;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    _sending.dispose();
    _zoneRow.dispose();
    _languageRow.dispose();
    super.dispose();
  }

  void _show(FormNote<_Field> note) {
    setState(() {
      _note = note;
      if (note.field == _Field.timeZone) _zoneRow.open = true;
    });
    if (note.field == _Field.timeZone) {
      _zoneRow.focusInside();
    } else {
      if (_nodes[note.field] case final node?) focusWhenAnswered(node);
    }
  }

  void _toggle(_OpenRow row) {
    setState(() => row.open = !row.open);
    row.open ? row.focusInside() : row.key.requestFocus();
  }

  void _submitFrom(_Field field) {
    focusAtEnter(_nodes[field]!);
    _submit();
  }

  void _submit() {
    if (_sending.busy) return;
    readBrowserFields();
    final code = _code.text.trim();
    final name = trimSpaces(_name.text);
    final email = _email.text.trim();
    final password = _password.text;
    if (code.isEmpty) {
      return _show(FormNote((texts) => texts.screensSetupCodeMissing, field: _Field.code));
    }
    if (!_visible.hasMatch(name)) {
      return _show(FormNote((texts) => texts.screensSetupNameMissing, field: _Field.name));
    }
    if (!_emailShape.hasMatch(email)) {
      return _show(FormNote((texts) => texts.screensSetupEmailInvalid, field: _Field.email));
    }
    if (newPasswordProblem(password) case final problem?) {
      return _show(FormNote((texts) => texts.passwordProblem(problem), field: _Field.password));
    }
    setState(() => _note = null);
    final request = SetupRequest(
      code: code,
      name: name,
      email: email,
      password: password,
      timeZone: _zone,
      language: Language.fromJson(ref.read(currentLanguageProvider).languageCode),
    );
    unawaited(_sending.run(() => _send(request)));
  }

  Future<void> _send(SetupRequest request) async {
    final texts = context.l10n;
    try {
      final entered = await ref.read(sessionProvider.notifier).setUp(request);
      // The browser or the phone may offer to keep the password.
      if (entered) TextInput.finishAutofillContext();
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      if (failure is! ServerMessage || !failure.isExpectedRefusal) {
        return _show(FormNote((texts) => texts.screensSetupUnavailable));
      }
      final field = _fieldOfCode[failure.code];
      if (field == _Field.timeZone) {
        final reported = ref.read(deviceTimeZonesProvider).reported();
        if (reported != request.timeZone && currentZoneName(reported) == request.timeZone) _reportedZone = reported;
      }
      _show(FormNote.server(failure.text, texts, field: field));
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final gaps = AuthGaps.compact(context);
    final language = ref.watch(currentLanguageProvider).languageCode;

    return AuthLayout(
      title: texts.screensSetupTitle,
      look: HeadingLook.h1,
      kicker: texts.screensSetupKicker,
      intro: texts.screensSetupIntro,
      children: [
        FormNoteRegion(id: 'setup', note: _note, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: _sending,
          builder: (context, _) => PasswordGroup(
            // Only a password that was accepted is worth keeping: see _send.
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ArcadeTextInput(
                  busy: _sending.busy,
                  id: 'code',
                  label: texts.screensSetupCode,
                  hint: texts.screensSetupCodeHint,
                  hintBefore: true,
                  controller: _code,
                  focusNode: _nodes[_Field.code],
                  invalidBecause: _note.about(_Field.code, texts),
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.code),
                ),
                SizedBox(height: gaps.field),
                ArcadeTextInput(
                  busy: _sending.busy,
                  id: 'name',
                  label: texts.screensSetupName,
                  placeholder: texts.screensSetupNamePlaceholder,
                  controller: _name,
                  focusNode: _nodes[_Field.name],
                  invalidBecause: _note.about(_Field.name, texts),
                  autofillHints: const [AutofillHints.name],
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.name),
                ),
                SizedBox(height: gaps.field),
                ArcadeTextInput(
                  busy: _sending.busy,
                  id: 'email',
                  label: texts.screensSignInEmail,
                  placeholder: texts.screensSignInEmailPlaceholder,
                  controller: _email,
                  focusNode: _nodes[_Field.email],
                  invalidBecause: _note.about(_Field.email, texts),
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.email),
                ),
                SizedBox(height: gaps.field),
                PasswordField(
                  busy: _sending.busy,
                  label: texts.screensSignInPassword,
                  words: texts.showHidePassword,
                  controller: _password,
                  focusNode: _nodes[_Field.password],
                  hint: texts.screensSetupPasswordHint,
                  invalidBecause: _note.about(_Field.password, texts),
                  isNew: true,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.password),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: gaps.field),
        TimeZoneRow(
          _before(texts.screensSetupZoneLine(zone: '')),
          strong: zoneCity(currentZoneName(_zone)),
          action: _openKey(
            _zoneRow,
            id: 'zone',
            name: _zoneRow.open ? texts.screensSetupZoneDoneName : texts.screensSetupZoneChangeName,
          ),
        ),
        if (_zoneRow.open) ...[
          SizedBox(height: gaps.field),
          _zoneRow.around(
            TimeZonePicker(
              label: texts.screensSetupZoneLabel,
              zones: ref.watch(deviceTimeZonesProvider).choices(_zone),
              value: _zone,
              invalidBecause: _note.about(_Field.timeZone, texts),
              onChanged: (zone) => setState(() => _zone = zone),
              alternate: switch (_reportedZone) {
                final zone? => SelectOption(zone, texts.screensSetupBrowserZone(zone: zone)),
                null => null,
              },
            ),
          ),
        ],
        SizedBox(height: gaps.field),
        TimeZoneRow(
          _before(texts.screensSetupLanguageLine(language: '')),
          strong: languageNames[language],
          action: _openKey(
            _languageRow,
            id: 'language',
            name: _languageRow.open ? texts.screensSetupLanguageDoneName : texts.screensSetupLanguageChangeName,
          ),
        ),
        if (_languageRow.open) ...[
          SizedBox(height: gaps.field),
          _languageRow.around(
            LanguageKeys(
              legend: texts.languageLegend,
              value: language,
              small: true,
              onChanged: (code) => ref.read(currentLanguageProvider.notifier).choose(code),
            ),
          ),
        ],
        SizedBox(height: gaps.start),
        PressStart(texts.screensSignInPress),
        SizedBox(height: gaps.press),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: ListenableBuilder(
            listenable: _sending,
            builder: (context, _) => ArcadeButton(
              id: 'setup',
              label: texts.screensSetupSubmit,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              busy: _sending.busy,
              onPressed: _submit,
            ),
          ),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 26),
          const DashedRule(),
          const SizedBox(height: 18),
          const ServerLine(),
        ],
      ],
    );
  }

  Widget _openKey(_OpenRow row, {required String id, required String name}) => ArcadeButton(
    id: id,
    label: row.open ? context.l10n.screensSetupZoneDone : context.l10n.screensSetupZoneChange,
    semanticLabel: name,
    size: ButtonSize.sm,
    expanded: row.open,
    tallTarget: true,
    focusNode: row.key,
    onPressed: () => _toggle(row),
  );
}

/// A line whose key opens a choice below it. Opening moves the focus into the choice; closing gives it back to the key.
class _OpenRow {
  final key = FocusNode();
  final _inside = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool open = false;

  Widget around(Widget choice) => Focus(focusNode: _inside, includeSemantics: false, child: choice);

  /// Once the choice is drawn. Its first stop for the Tab key: the select, or the key of the language in use.
  void focusInside() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _inside.traversalDescendants.firstOrNull?.requestFocus());

  void dispose() {
    key.dispose();
    _inside.dispose();
  }
}

/// A line such as "Your days follow <b>Paris</b>" up to its strong part, which ends it in every language.
String _before(String line) => plainText(line).trimRight();

/// Something other than white space and characters that nobody sees. The server has the last word.
final _visible = RegExp(r'[^\s\p{Cf}]', unicode: true);
final _emailShape = RegExp(r'^[^\s@]+@[^\s@]+$');
