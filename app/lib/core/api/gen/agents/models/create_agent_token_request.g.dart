// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'create_agent_token_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CreateAgentTokenRequest _$CreateAgentTokenRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['password', 'name', 'access', 'tools', 'lifetime_days'],
    requiredKeys: const ['password', 'name', 'access'],
    disallowNullValues: const ['access', 'tools', 'lifetime_days'],
  );
  return CreateAgentTokenRequest(
    password: CreateAgentTokenRequest._read_password(json['password']),
    name: CreateAgentTokenRequest._read_name(json['name']),
    access: CreateAgentTokenRequest._read_access(json['access']),
    tools: CreateAgentTokenRequest._read_tools(json['tools']),
    lifetimeDays: CreateAgentTokenRequest._read_lifetimeDays(
      json['lifetime_days'],
    ),
  );
}

Map<String, dynamic> _$CreateAgentTokenRequestToJson(
  CreateAgentTokenRequest instance,
) => <String, dynamic>{
  'password': CreateAgentTokenRequest._write_password(instance.password),
  'name': CreateAgentTokenRequest._write_name(instance.name),
  'access': ?CreateAgentTokenRequest._write_access(instance.access),
  'tools': ?CreateAgentTokenRequest._write_tools(instance.tools),
  'lifetime_days': ?CreateAgentTokenRequest._write_lifetimeDays(
    instance.lifetimeDays,
  ),
};
