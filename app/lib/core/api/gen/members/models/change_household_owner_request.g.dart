// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'change_household_owner_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ChangeHouseholdOwnerRequest _$ChangeHouseholdOwnerRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['member_id', 'password'],
    requiredKeys: const ['member_id', 'password'],
    disallowNullValues: const ['member_id'],
  );
  return ChangeHouseholdOwnerRequest(
    memberId: json['member_id'] as String,
    password: ChangeHouseholdOwnerRequest._read_password(json['password']),
  );
}

Map<String, dynamic> _$ChangeHouseholdOwnerRequestToJson(
  ChangeHouseholdOwnerRequest instance,
) => <String, dynamic>{
  'member_id': instance.memberId,
  'password': ChangeHouseholdOwnerRequest._write_password(instance.password),
};
