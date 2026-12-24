import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// What the note above a form says. Keep one in the state of the screen, and make a new one each time that something is
/// to be said: a screen reader then hears it, also when it says the same as before.
class FormNote<F extends Enum> {
  /// Our own sentence. It is worded when it is drawn, so it follows a change of language.
  FormNote(String Function(AppLocalizations texts) this._words, {this.field}) : _text = null, _language = null;

  /// The server's sentence, in the language of [texts]. After a change of language it is no longer shown.
  FormNote.server(String this._text, AppLocalizations texts, {this.field})
    : _words = null,
      _language = texts.localeName;

  final String Function(AppLocalizations texts)? _words;
  final String? _text;
  final String? _language;

  /// The field that it is about.
  final F? field;

  /// The words now, or null when there are none in this language.
  String? words(AppLocalizations texts) => switch (_words) {
    final words? => words(texts),
    null => _language == texts.localeName ? _text : null,
  };
}

extension FormNoteAbout<F extends Enum> on FormNote<F>? {
  /// For [ArcadeTextInput.invalidBecause]: the words when the note is about [field], and otherwise null.
  String? about(F field, AppLocalizations texts) => this?.field == field ? this?.words(texts) : null;
}

/// The place of the note above the fields of a form. It is always in the page. Every note there is a refusal or a
/// missing field, so it is an alert.
class FormNoteRegion extends StatelessWidget {
  const FormNoteRegion({
    super.key,
    required this.id,
    required this.note,
    required this.above,
    required this.below,
    this.more,
  });

  /// Its name for tests: `note.<id>`.
  final String id;
  final FormNote? note;

  /// The room between the text before the form and the form. A note stands [above] below that text, and [below] above the
  /// first field.
  final double above;
  final double below;

  /// What follows the words, such as a link: see `TextLink.span`.
  final InlineSpan? more;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    final words = note?.words(context.l10n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoteRegion(
          id: id,
          alert: true,
          gap: above,
          child: words == null
              ? null
              : Note.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: more == null ? words : '$words '),
                      ?more,
                    ],
                  ),
                  key: ObjectKey(note),
                ),
        ),
        SizedBox(height: words == null ? above : below),
      ],
    );
  }
}
