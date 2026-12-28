// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'step_tick.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

StepTick _$StepTickFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['ticked'],
    requiredKeys: const ['ticked'],
    disallowNullValues: const ['ticked'],
  );
  return StepTick(ticked: json['ticked'] as bool);
}

Map<String, dynamic> _$StepTickToJson(StepTick instance) => <String, dynamic>{
  'ticked': instance.ticked,
};
