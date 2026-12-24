import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/device/time_zones.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../auth_writes.dart';
import '../form_note.dart';
import '../household_creation.dart';
import '../password.dart';
import '../press_start.dart';

/// What a note can be about. The time zone has no field of its own: its picker opens.
enum _Field { name, email, password, timeZone }

/// The field that a refusal of the server is about, by its code.
const _fieldOfCode = {
  'invalid_name': _Field.name,
  'invalid_email': _Field.email,
  'password_too_short': _Field.password,
  'invalid_time_zone': _Field.timeZone,
};

/// The form of `/create`. It asks for an email with a link, and [onAccepted] is told when the server took it.
///
/// The password lives in the field until the request goes. It never enters a provider.
class CreateForm extends ConsumerStatefulWidget {
  const CreateForm({super.key, required this.onAccepted});

  final VoidCallback onAccepted;

  @override
  ConsumerState<CreateForm> createState() => _CreateFormState();
}

class _CreateFormState extends ConsumerState<CreateForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nodes = {
    for (final field in [_Field.name, _Field.email, _Field.password]) field: FocusNode(),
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
      _nodes[note.field]?.requestFocus();
    }
  }

  void _toggle(_OpenRow row) {
    setState(() => row.open = !row.open);
    row.open ? row.focusInside() : row.key.requestFocus();
  }

  /// Enter in a field. Flutter takes the focus away from the field at that key; a browser does not.
  void _submitFrom(_Field field) {
    _nodes[field]!.requestFocus();
    _submit();
  }

  void _submit() {
    if (_sending.busy) return;
    readBrowserFields();
    final name = _trimSpaces(_name.text);
    final email = _email.text.trim();
    final password = _password.text;
    if (!_visible.hasMatch(name)) {
      return _show(FormNote((texts) => texts.screensCreateNameMissing, field: _Field.name));
    }
    if (!_emailShape.hasMatch(email)) {
      return _show(FormNote((texts) => texts.screensCreateEmailInvalid, field: _Field.email));
    }
    if (newPasswordProblem(password) case final problem?) {
      return _show(FormNote((texts) => texts.passwordProblem(problem), field: _Field.password));
    }
    setState(() => _note = null);
    unawaited(
      _sending.run(() => _send(HouseholdSignup(name: name, email: email, password: password, timeZone: _zone))),
    );
  }

  Future<void> _send(HouseholdSignup signup) async {
    final texts = context.l10n;
    final outcome = await ref.read(authWritesProvider).askForHousehold(signup);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        // The browser or the phone may offer to keep the password: the next screen asks for it.
        TextInput.finishAutofillContext();
        widget.onAccepted();
      case Refused(words: null):
        _show(FormNote((texts) => texts.screensCreateUnavailable));
      case Refused(:final words?, :final code):
        final field = _fieldOfCode[code];
        if (field == _Field.timeZone) {
          final reported = ref.read(deviceTimeZonesProvider).reported();
          if (reported != signup.timeZone && currentZoneName(reported) == signup.timeZone) _reportedZone = reported;
        }
        _show(FormNote.server(words, texts, field: field));
        // Closed since the screen was drawn: the screen reads this and leaves for sign-in.
        if (code == 'household_creation_closed') ref.read(householdCreationStateProvider.notifier).reread();
      case Dropped():
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final type = context.type;
    final gaps = AuthGaps.compact(context);
    final language = ref.watch(currentLanguageProvider).languageCode;

    return AuthLayout(
      id: 'form',
      title: texts.screensCreateTitle,
      look: HeadingLook.h1,
      kicker: texts.screensCreateKicker,
      intro: texts.screensCreateIntro,
      children: [
        SizedBox(height: gaps.aside),
        Semantics(
          container: true,
          explicitChildNodes: true,
          role: SemanticsRole.region,
          identifier: 'section.join',
          label: texts.screensCreateJoinTitle,
          child: Note(
            texts.screensCreateJoinText,
            look: NoteLook.aside,
            title: texts.screensCreateJoinTitle,
            compact: context.isComputer || !context.isWide,
          ),
        ),
        FormNoteRegion(id: 'create', note: _note, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: _sending,
          builder: (context, _) => AutofillGroup(
            // Only a password that was accepted is worth keeping: see _send.
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ArcadeTextInput(
                  busy: _sending.busy,
                  id: 'name',
                  label: texts.screensCreateName,
                  placeholder: texts.screensCreateNamePlaceholder,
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
                  hint: texts.screensCreatePasswordHint,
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
          _before(texts.screensCreateZoneLine(zone: '')),
          strong: zoneCity(currentZoneName(_zone)),
          action: _openKey(
            _zoneRow,
            id: 'zone',
            name: _zoneRow.open ? texts.screensCreateZoneDoneName : texts.screensCreateZoneChangeName,
          ),
        ),
        if (_zoneRow.open) ...[
          SizedBox(height: gaps.field),
          _zoneRow.around(
            TimeZonePicker(
              label: texts.screensCreateZoneLabel,
              zones: ref.watch(deviceTimeZonesProvider).choices(_zone),
              value: _zone,
              invalidBecause: _note.about(_Field.timeZone, texts),
              onChanged: (zone) => setState(() => _zone = zone),
              alternate: switch (_reportedZone) {
                final zone? => SelectOption(zone, texts.screensCreateBrowserZone(zone: zone)),
                null => null,
              },
            ),
          ),
        ],
        SizedBox(height: gaps.field),
        TimeZoneRow(
          _before(texts.screensCreateLanguageLine(language: '')),
          strong: languageNames[language],
          action: _openKey(
            _languageRow,
            id: 'language',
            name: _languageRow.open ? texts.screensCreateLanguageDoneName : texts.screensCreateLanguageChangeName,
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
              id: 'create',
              label: texts.screensCreateSubmit,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              busy: _sending.busy,
              onPressed: _submit,
            ),
          ),
        ),
        const SizedBox(height: 26),
        const DashedRule(),
        const SizedBox(height: 18),
        ArcadeText.rich(
          TextSpan(
            children: richText(texts.screensCreateHaveAccount, {
              'signin': (children) => TextLink.span(
                context,
                TextSpan(children: children).toPlainText(),
                id: 'signin',
                url: '/signin',
                onPressed: () => context.go('/signin'),
              ),
            }),
          ),
          style: type.small,
        ),
      ],
    );
  }

  Widget _openKey(_OpenRow row, {required String id, required String name}) => ArcadeButton(
    id: id,
    label: row.open ? context.l10n.screensCreateZoneDone : context.l10n.screensCreateZoneChange,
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
String _before(String line) => TextSpan(children: richText(line, const {})).toPlainText().trimRight();

/// Something other than white space and characters that nobody sees. The server has the last word.
final _visible = RegExp(r'[^\s\p{Cf}]', unicode: true);
final _emailShape = RegExp(r'^[^\s@]+@[^\s@]+$');

/// Without the spaces at both ends, as the server does it. Not `trim`: that also takes tabs and line breaks, which the
/// server must see to refuse them.
String _trimSpaces(String text) => text.replaceAll(RegExp(r'^\p{Zs}+|(?<!\p{Zs})\p{Zs}+$', unicode: true), '');
