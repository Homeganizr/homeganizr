// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_agent_settings_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpdateAgentSettingsRequest _$UpdateAgentSettingsRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['enabled', 'switch_off', 'switch_on'],
    disallowNullValues: const ['enabled', 'switch_off', 'switch_on'],
  );
  return UpdateAgentSettingsRequest(
    enabled: json['enabled'] as bool?,
    switchOff: UpdateAgentSettingsRequest._read_switchOff(json['switch_off']),
    switchOn: UpdateAgentSettingsRequest._read_switchOn(json['switch_on']),
  );
}

Map<String, dynamic> _$UpdateAgentSettingsRequestToJson(
  UpdateAgentSettingsRequest instance,
) => <String, dynamic>{
  'enabled': ?instance.enabled,
  'switch_off': ?UpdateAgentSettingsRequest._write_switchOff(
    instance.switchOff,
  ),
  'switch_on': ?UpdateAgentSettingsRequest._write_switchOn(instance.switchOn),
};
