// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'one_off_when.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

OneOffOnDay _$OneOffOnDayFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['date'],
    requiredKeys: const ['date'],
    disallowNullValues: const ['date'],
  );
  return OneOffOnDay(date: json['date'] as String);
}

Map<String, dynamic> _$OneOffOnDayToJson(OneOffOnDay instance) =>
    <String, dynamic>{'date': instance.date};

OneOffByDeadline _$OneOffByDeadlineFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['date'],
    requiredKeys: const ['date'],
    disallowNullValues: const ['date'],
  );
  return OneOffByDeadline(date: json['date'] as String);
}

Map<String, dynamic> _$OneOffByDeadlineToJson(OneOffByDeadline instance) =>
    <String, dynamic>{'date': instance.date};

OneOffNoDate _$OneOffNoDateFromJson(Map<String, dynamic> json) {
  $checkKeys(json, allowedKeys: const []);
  return OneOffNoDate();
}

Map<String, dynamic> _$OneOffNoDateToJson(OneOffNoDate instance) =>
    <String, dynamic>{};
