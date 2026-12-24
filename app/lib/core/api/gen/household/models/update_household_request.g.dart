// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_household_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpdateHouseholdRequest _$UpdateHouseholdRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['time_zone'],
    requiredKeys: const ['time_zone'],
    disallowNullValues: const ['time_zone'],
  );
  return UpdateHouseholdRequest(timeZone: json['time_zone'] as String);
}

Map<String, dynamic> _$UpdateHouseholdRequestToJson(
  UpdateHouseholdRequest instance,
) => <String, dynamic>{'time_zone': instance.timeZone};
