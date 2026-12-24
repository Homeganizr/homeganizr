import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'password_again.dart';

/// "Add a member": a name, an email and the owner's own password, asked again. Only the owner sees it.
///
/// What is typed belongs to this form, so a list that changes above it loses nothing. The password lives in its field
/// and nowhere else.
class AddMemberForm extends StatefulWidget {
  const AddMemberForm({super.key, required this.nameNode});

  /// The panel moves the focus to the name when a row goes and no other is left.
  final FocusNode nameNode;

  @override
  State<AddMemberForm> createState() => _AddMemberFormState();
}

class _AddMemberFormState extends State<AddMemberForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordNode = FocusNode();

  @override
  void dispose() {
    for (final field in [_name, _email, _password]) {
      field.dispose();
    }
    _passwordNode.dispose();
    super.dispose();
  }

  // Nothing is sent yet.
  void _submit() {}

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DashedRule(),
        const SizedBox(height: 18),
        SmallLabel(texts.membersAddTitle, tint: Tint.yellow),
        const SizedBox(height: 10),
        ArcadeTextInput(
          id: 'member.name',
          label: texts.membersNameLabel,
          controller: _name,
          focusNode: widget.nameNode,
          textInputAction: TextInputAction.go,
        ),
        const SizedBox(height: 14),
        ArcadeTextInput(
          id: 'member.email',
          label: texts.membersEmailLabel,
          hint: texts.membersEmailHint,
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.go,
        ),
        const SizedBox(height: 10),
        PasswordAgain(
          id: 'member.password',
          controller: _password,
          focusNode: _passwordNode,
          problem: null,
          busy: false,
          onChanged: () {},
          onSubmitted: _submit,
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
            child: ArcadeButton(
              id: 'member.add',
              label: texts.membersAddKey,
              variant: ButtonVariant.primary,
              onPressed: _submit,
            ),
          ),
        ),
      ],
    );
  }
}
