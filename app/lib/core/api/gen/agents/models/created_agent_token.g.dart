// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'created_agent_token.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CreatedAgentToken _$CreatedAgentTokenFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['token', 'secret'],
    disallowNullValues: const ['token', 'secret'],
  );
  return CreatedAgentToken(
    token: AgentToken.fromJson(json['token'] as Map<String, dynamic>),
    secret: json['secret'] as String,
    additionalProperties:
        CreatedAgentToken._extras(json, 'additionalProperties') == null
        ? const {}
        : CreatedAgentToken._readExtras(
            CreatedAgentToken._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$CreatedAgentTokenToJson(CreatedAgentToken instance) =>
    <String, dynamic>{
      'token': instance.token.toJson(),
      'secret': instance.secret,
    };
