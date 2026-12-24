import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/auth/password.dart';

void main() {
  test('a password has 10 to 256 characters, and an emoji is one', () {
    expect(newPasswordProblem('123456789'), PasswordProblem.tooShort);
    expect(newPasswordProblem('😀' * 9), PasswordProblem.tooShort);
    expect(newPasswordProblem('😀' * 10), isNull);
    expect(newPasswordProblem('😀' * 256), isNull);
    expect(newPasswordProblem('a' * 257), PasswordProblem.tooLong);
  });
}
