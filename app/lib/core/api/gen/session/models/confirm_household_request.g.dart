// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'confirm_household_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ConfirmHouseholdRequest _$ConfirmHouseholdRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['token', 'password'],
    requiredKeys: const ['token', 'password'],
    disallowNullValues: const ['token', 'password'],
  );
  return ConfirmHouseholdRequest(
    token: json['token'] as String,
    password: json['password'] as String,
  );
}

Map<String, dynamic> _$ConfirmHouseholdRequestToJson(
  ConfirmHouseholdRequest instance,
) => <String, dynamic>{'token': instance.token, 'password': instance.password};
