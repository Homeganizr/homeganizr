// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'demo_sign_in.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DemoSignIn _$DemoSignInFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['email', 'password'],
    disallowNullValues: const ['email', 'password'],
  );
  return DemoSignIn(
    email: json['email'] as String,
    password: json['password'] as String,
    additionalProperties:
        DemoSignIn._extras(json, 'additionalProperties') == null
        ? const {}
        : DemoSignIn._readExtras(
            DemoSignIn._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$DemoSignInToJson(DemoSignIn instance) =>
    <String, dynamic>{'email': instance.email, 'password': instance.password};
