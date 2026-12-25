// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_too_old.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AppTooOld _$AppTooOldFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['code', 'message', 'minimum_app_version'],
    disallowNullValues: const ['code', 'message', 'minimum_app_version'],
  );
  return AppTooOld(
    code: json['code'] as String,
    message: json['message'] as String,
    minimumAppVersion: json['minimum_app_version'] as String,
    additionalProperties:
        AppTooOld._extras(json, 'additionalProperties') == null
        ? const {}
        : AppTooOld._readExtras(
            AppTooOld._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$AppTooOldToJson(AppTooOld instance) => <String, dynamic>{
  'code': instance.code,
  'message': instance.message,
  'minimum_app_version': instance.minimumAppVersion,
};
