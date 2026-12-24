// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'create_agent_token_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CreateAgentTokenRequest {


/// Create a copy of CreateAgentTokenRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreateAgentTokenRequestCopyWith<CreateAgentTokenRequest> get copyWith => _$CreateAgentTokenRequestCopyWithImpl<CreateAgentTokenRequest>(this as CreateAgentTokenRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as CreateAgentTokenRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateAgentTokenRequest&&(identical(other.password, _this.password) || other.password == _this.password)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.access, _this.access) || other.access == _this.access)&&const DeepCollectionEquality().equals(other.tools, _this.tools)&&(identical(other.lifetimeDays, _this.lifetimeDays) || other.lifetimeDays == _this.lifetimeDays));
}


@override
int get hashCode {
  final _this = this as CreateAgentTokenRequest;
  return Object.hash(runtimeType,_this.password,_this.name,_this.access,const DeepCollectionEquality().hash(_this.tools),_this.lifetimeDays);
}

@override
String toString() {
  final _this = this as CreateAgentTokenRequest;
  return 'CreateAgentTokenRequest(password: ${_this.password}, name: ${_this.name}, access: ${_this.access}, tools: ${_this.tools}, lifetimeDays: ${_this.lifetimeDays})';
}


}

/// @nodoc
abstract mixin class $CreateAgentTokenRequestCopyWith<$Res>  {
  factory $CreateAgentTokenRequestCopyWith(CreateAgentTokenRequest value, $Res Function(CreateAgentTokenRequest) _then) = _$CreateAgentTokenRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: CreateAgentTokenRequest._read_password, toJson: CreateAgentTokenRequest._write_password) PasswordAgain password,@JsonKey(required: true, fromJson: CreateAgentTokenRequest._read_name, toJson: CreateAgentTokenRequest._write_name) AgentTokenName name,@JsonKey(required: true, disallowNullValue: true, fromJson: CreateAgentTokenRequest._read_access, toJson: CreateAgentTokenRequest._write_access) AgentAccess access,@JsonKey(disallowNullValue: true, includeIfNull: false, fromJson: CreateAgentTokenRequest._read_tools, toJson: CreateAgentTokenRequest._write_tools) List<AgentToolName>? tools,@JsonKey(name: "lifetime_days", disallowNullValue: true, includeIfNull: false, fromJson: CreateAgentTokenRequest._read_lifetimeDays, toJson: CreateAgentTokenRequest._write_lifetimeDays) CreateAgentTokenRequestLifetimeDays? lifetimeDays
});


$PasswordAgainCopyWith<$Res> get password;$AgentTokenNameCopyWith<$Res> get name;

}
/// @nodoc
class _$CreateAgentTokenRequestCopyWithImpl<$Res>
    implements $CreateAgentTokenRequestCopyWith<$Res> {
  _$CreateAgentTokenRequestCopyWithImpl(this._self, this._then);

  final CreateAgentTokenRequest _self;
  final $Res Function(CreateAgentTokenRequest) _then;

/// Create a copy of CreateAgentTokenRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? password = null,Object? name = null,Object? access = null,Object? tools = freezed,Object? lifetimeDays = freezed,}) {
  return _then(CreateAgentTokenRequest(
password: null == password ? _self.password : password // ignore: cast_nullable_to_non_nullable
as PasswordAgain,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as AgentTokenName,access: null == access ? _self.access : access // ignore: cast_nullable_to_non_nullable
as AgentAccess,tools: freezed == tools ? _self.tools : tools // ignore: cast_nullable_to_non_nullable
as List<AgentToolName>?,lifetimeDays: freezed == lifetimeDays ? _self.lifetimeDays : lifetimeDays // ignore: cast_nullable_to_non_nullable
as CreateAgentTokenRequestLifetimeDays?,
  ));
}
/// Create a copy of CreateAgentTokenRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PasswordAgainCopyWith<$Res> get password {
  
  return $PasswordAgainCopyWith<$Res>(_self.password, (value) {
    return _then(_self.copyWith(password: value));
  });
}/// Create a copy of CreateAgentTokenRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AgentTokenNameCopyWith<$Res> get name {
  
  return $AgentTokenNameCopyWith<$Res>(_self.name, (value) {
    return _then(_self.copyWith(name: value));
  });
}
}


/// Adds pattern-matching-related methods to [CreateAgentTokenRequest].
extension CreateAgentTokenRequestPatterns on CreateAgentTokenRequest {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({required TResult orElse(),}){
final _that = this;
switch (_that) {
case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({required TResult orElse(),}) {final _that = this;
switch (_that) {
case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
  return null;

}
}

}

// dart format on
