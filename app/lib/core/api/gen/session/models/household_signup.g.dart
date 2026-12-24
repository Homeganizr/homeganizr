// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household_signup.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HouseholdSignup _$HouseholdSignupFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['name', 'email', 'password', 'time_zone'],
    requiredKeys: const ['name', 'email', 'password', 'time_zone'],
    disallowNullValues: const ['name', 'email', 'password', 'time_zone'],
  );
  return HouseholdSignup(
    name: json['name'] as String,
    email: json['email'] as String,
    password: json['password'] as String,
    timeZone: json['time_zone'] as String,
  );
}

Map<String, dynamic> _$HouseholdSignupToJson(HouseholdSignup instance) =>
    <String, dynamic>{
      'name': instance.name,
      'email': instance.email,
      'password': instance.password,
      'time_zone': instance.timeZone,
    };
