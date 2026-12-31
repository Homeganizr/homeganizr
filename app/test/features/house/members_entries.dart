import 'package:homeganizr/core/api/gen/homeganizr_api.dart';

import '../support.dart';

/// The server's answers about the members and the invites. They go through the contract's own classes, so a field that
/// the contract does not have fails the test.
Map<String, Object?> listed(String id, String name, {String colour = 'lime', bool owner = false, bool? twoStep}) =>
    ListedMember.fromJson({'id': id, 'name': name, 'colour': colour, 'owner': owner, 'two_step_sign_in': ?twoStep})
        .toJson();

Map<String, Object?> invite(
  String id,
  String name, {
  String expiresAt = '2099-01-10T12:00:00Z',
  bool deliveryFailed = false,
}) => Invite.fromJson({
  'id': id,
  'name': name,
  'email': '$id@example.test',
  'expires_at': expiresAt,
  'delivery_failed': deliveryFailed,
}).toJson();

final sam = listed('sam', 'Sam', colour: 'yellow', owner: true);
final noor = listed('noor', 'Noor');
final lee = listed('lee', 'Lee', colour: 'sky');
final kim = invite('kim', 'Kim');
final robin = invite('robin', 'Robin');

/// Somebody who did not create the household.
Map<String, Object?> notTheOwner() {
  final me = member(id: 'noor');
  return {
    ...me,
    'member': {...me['member']! as Map<String, Object?>, 'owner': false},
  };
}
