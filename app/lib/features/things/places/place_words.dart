import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';

/// Why the name of a place was not saved. [parent] is the name of the place that holds it.
String placeNameRefusal(AppLocalizations texts, Refused<Place> refused, {required String parent}) =>
    switch (refused.code) {
      'invalid_name' => texts.placesNoteInvalid,
      'place_name_taken' => texts.placesNoteTaken(parent: parent),
      'too_many_places' => texts.placesNoteTooMany,
      'place_too_deep' => texts.placesNoteTooDeep,
      'parent_not_found' => texts.placesNoteParentGone,
      _ => refused.words ?? texts.placesNoteFailed,
    };

/// Why a place was not moved into [to].
String placeMoveRefusal(AppLocalizations texts, Refused<Place> refused, {required String name, required Place to}) =>
    switch (refused.code) {
      'place_inside_itself' => texts.pickerInsideItself,
      'place_too_deep' => texts.placesNoteTooDeep,
      'place_name_taken' => texts.pickerNameTaken(parent: to.name, name: name),
      'parent_not_found' => texts.pickerParentGone,
      _ => refused.words ?? texts.placesNoteFailed,
    };
