// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_change_state.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EmailChangeState _$EmailChangeStateFromJson(Map<String, dynamic> json) {
  $checkKeys(json, disallowNullValues: const ['waiting']);
  return EmailChangeState(
    waiting: json['waiting'] == null
        ? null
        : EmailChange.fromJson(json['waiting'] as Map<String, dynamic>),
    additionalProperties:
        EmailChangeState._extras(json, 'additionalProperties') == null
        ? const {}
        : EmailChangeState._readExtras(
            EmailChangeState._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$EmailChangeStateToJson(EmailChangeState instance) =>
    <String, dynamic>{'waiting': ?instance.waiting?.toJson()};
