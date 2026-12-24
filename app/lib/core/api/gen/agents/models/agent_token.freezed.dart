// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'agent_token.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AgentToken {


/// Create a copy of AgentToken
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AgentTokenCopyWith<AgentToken> get copyWith => _$AgentTokenCopyWithImpl<AgentToken>(this as AgentToken, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as AgentToken;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentToken&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.access, _this.access) || other.access == _this.access)&&const DeepCollectionEquality().equals(other.tools, _this.tools)&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt)&&(identical(other.expiresAt, _this.expiresAt) || other.expiresAt == _this.expiresAt)&&(identical(other.lastUsedAt, _this.lastUsedAt) || other.lastUsedAt == _this.lastUsedAt)&&(identical(other.revokedAt, _this.revokedAt) || other.revokedAt == _this.revokedAt)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as AgentToken;
  return Object.hash(runtimeType,_this.id,_this.name,_this.access,const DeepCollectionEquality().hash(_this.tools),_this.state,_this.createdAt,_this.expiresAt,_this.lastUsedAt,_this.revokedAt,const DeepCollectionEquality().hash(_this.additionalProperties));
}

@override
String toString() {
  final _this = this as AgentToken;
  return 'AgentToken(id: ${_this.id}, name: ${_this.name}, access: ${_this.access}, tools: ${_this.tools}, state: ${_this.state}, createdAt: ${_this.createdAt}, expiresAt: ${_this.expiresAt}, lastUsedAt: ${_this.lastUsedAt}, revokedAt: ${_this.revokedAt}, additionalProperties: ${_this.additionalProperties})';
}


}

/// @nodoc
abstract mixin class $AgentTokenCopyWith<$Res>  {
  factory $AgentTokenCopyWith(AgentToken value, $Res Function(AgentToken) _then) = _$AgentTokenCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String id,@JsonKey(required: true, disallowNullValue: true) String name,@JsonKey(required: true, disallowNullValue: true, fromJson: AgentToken._read_access, toJson: AgentToken._write_access) AgentAccess access,@JsonKey(required: true, disallowNullValue: true) List<String> tools,@JsonKey(required: true, disallowNullValue: true, fromJson: AgentToken._read_state, toJson: AgentToken._write_state) AgentTokenState state,@JsonKey(name: "created_at", required: true, disallowNullValue: true, fromJson: AgentToken._read_createdAt, toJson: AgentToken._write_createdAt) DateTime createdAt,@JsonKey(name: "expires_at", required: true, disallowNullValue: true, fromJson: AgentToken._read_expiresAt, toJson: AgentToken._write_expiresAt) DateTime expiresAt,@JsonKey(name: "last_used_at", disallowNullValue: true, includeIfNull: false, fromJson: AgentToken._read_lastUsedAt, toJson: AgentToken._write_lastUsedAt) DateTime? lastUsedAt,@JsonKey(name: "revoked_at", disallowNullValue: true, includeIfNull: false, fromJson: AgentToken._read_revokedAt, toJson: AgentToken._write_revokedAt) DateTime? revokedAt,@JsonKey(readValue: AgentToken._extras, fromJson: AgentToken._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});




}
/// @nodoc
class _$AgentTokenCopyWithImpl<$Res>
    implements $AgentTokenCopyWith<$Res> {
  _$AgentTokenCopyWithImpl(this._self, this._then);

  final AgentToken _self;
  final $Res Function(AgentToken) _then;

/// Create a copy of AgentToken
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? access = null,Object? tools = null,Object? state = null,Object? createdAt = null,Object? expiresAt = null,Object? lastUsedAt = freezed,Object? revokedAt = freezed,Object? additionalProperties = null,}) {
  return _then(AgentToken(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,access: null == access ? _self.access : access // ignore: cast_nullable_to_non_nullable
as AgentAccess,tools: null == tools ? _self.tools : tools // ignore: cast_nullable_to_non_nullable
as List<String>,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as AgentTokenState,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,expiresAt: null == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime,lastUsedAt: freezed == lastUsedAt ? _self.lastUsedAt : lastUsedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,revokedAt: freezed == revokedAt ? _self.revokedAt : revokedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}

}


/// Adds pattern-matching-related methods to [AgentToken].
extension AgentTokenPatterns on AgentToken {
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
