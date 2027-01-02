// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ws_message.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WSHello _$WSHelloFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['version'],
    disallowNullValues: const ['version'],
  );
  return WSHello(version: json['version'] as String);
}

Map<String, dynamic> _$WSHelloToJson(WSHello instance) => <String, dynamic>{
  'version': instance.version,
};

WSMeUpdated _$WSMeUpdatedFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['me'],
    disallowNullValues: const ['me'],
  );
  return WSMeUpdated(me: Me.fromJson(json['me'] as Map<String, dynamic>));
}

Map<String, dynamic> _$WSMeUpdatedToJson(WSMeUpdated instance) =>
    <String, dynamic>{'me': instance.me.toJson()};

WSSessionEnded _$WSSessionEndedFromJson(Map<String, dynamic> json) =>
    WSSessionEnded();

Map<String, dynamic> _$WSSessionEndedToJson(WSSessionEnded instance) =>
    <String, dynamic>{};

WSPlacesChanged _$WSPlacesChangedFromJson(Map<String, dynamic> json) =>
    WSPlacesChanged();

Map<String, dynamic> _$WSPlacesChangedToJson(WSPlacesChanged instance) =>
    <String, dynamic>{};

WSItemsChanged _$WSItemsChangedFromJson(Map<String, dynamic> json) =>
    WSItemsChanged();

Map<String, dynamic> _$WSItemsChangedToJson(WSItemsChanged instance) =>
    <String, dynamic>{};

WSTasksChanged _$WSTasksChangedFromJson(Map<String, dynamic> json) =>
    WSTasksChanged();

Map<String, dynamic> _$WSTasksChangedToJson(WSTasksChanged instance) =>
    <String, dynamic>{};

WSMembersChanged _$WSMembersChangedFromJson(Map<String, dynamic> json) =>
    WSMembersChanged();

Map<String, dynamic> _$WSMembersChangedToJson(WSMembersChanged instance) =>
    <String, dynamic>{};

WSInvitesChanged _$WSInvitesChangedFromJson(Map<String, dynamic> json) =>
    WSInvitesChanged();

Map<String, dynamic> _$WSInvitesChangedToJson(WSInvitesChanged instance) =>
    <String, dynamic>{};

WSHouseholdChanged _$WSHouseholdChangedFromJson(Map<String, dynamic> json) =>
    WSHouseholdChanged();

Map<String, dynamic> _$WSHouseholdChangedToJson(WSHouseholdChanged instance) =>
    <String, dynamic>{};

WSAgentSettingsChanged _$WSAgentSettingsChangedFromJson(
  Map<String, dynamic> json,
) => WSAgentSettingsChanged();

Map<String, dynamic> _$WSAgentSettingsChangedToJson(
  WSAgentSettingsChanged instance,
) => <String, dynamic>{};

WSAgentTokensChanged _$WSAgentTokensChangedFromJson(
  Map<String, dynamic> json,
) => WSAgentTokensChanged();

Map<String, dynamic> _$WSAgentTokensChangedToJson(
  WSAgentTokensChanged instance,
) => <String, dynamic>{};

WSDevicesChanged _$WSDevicesChangedFromJson(Map<String, dynamic> json) =>
    WSDevicesChanged();

Map<String, dynamic> _$WSDevicesChangedToJson(WSDevicesChanged instance) =>
    <String, dynamic>{};

WSEmailChangeChanged _$WSEmailChangeChangedFromJson(
  Map<String, dynamic> json,
) => WSEmailChangeChanged();

Map<String, dynamic> _$WSEmailChangeChangedToJson(
  WSEmailChangeChanged instance,
) => <String, dynamic>{};
