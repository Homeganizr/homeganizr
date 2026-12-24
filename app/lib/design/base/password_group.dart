import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The [AutofillGroup] of a form with a password. In Flutter's own one, the keyboard of an Android phone is not told that
/// it may learn nothing from the field: the group leaves that out of what it passes on.
class PasswordGroup extends AutofillGroup {
  const PasswordGroup({super.key, required super.child, super.onDisposeAction});

  @override
  AutofillGroupState createState() => _PasswordGroupState();
}

class _PasswordGroupState extends AutofillGroupState {
  @override
  TextInputConnection attach(TextInputClient trigger, TextInputConfiguration configuration) => kIsWeb
      ? super.attach(trigger, configuration)
      : TextInput.attach(
          trigger,
          _Whole(configuration, [for (final client in autofillClients) client.textInputConfiguration]),
        );
}

/// What Flutter's group sends, with every setting of the field.
class _Whole extends TextInputConfiguration {
  _Whole(this._field, this._all)
    : super(viewId: _field.viewId, inputType: _field.inputType, inputAction: _field.inputAction);

  final TextInputConfiguration _field;
  final List<TextInputConfiguration> _all;

  @override
  Map<String, dynamic> toJson() => {
    ..._field.toJson(),
    'fields': [for (final one in _all) one.toJson()],
  };
}
