/// The address of a place's own screen, which its label holds: the address of the server ([origin]) and the id of the
/// place. Labels are on boxes for years: keep this address working.
String labelAddress(String placeId, {required String origin}) => '$origin/things/$placeId';
