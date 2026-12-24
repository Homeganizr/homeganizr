// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'update_agent_settings_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$UpdateAgentSettingsRequest {


/// Create a copy of UpdateAgentSettingsRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UpdateAgentSettingsRequestCopyWith<UpdateAgentSettingsRequest> get copyWith => _$UpdateAgentSettingsRequestCopyWithImpl<UpdateAgentSettingsRequest>(this as UpdateAgentSettingsRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UpdateAgentSettingsRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UpdateAgentSettingsRequest&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled)&&const DeepCollectionEquality().equals(other.switchOff, _this.switchOff)&&const DeepCollectionEquality().equals(other.switchOn, _this.switchOn));
}


@override
int get hashCode {
  final _this = this as UpdateAgentSettingsRequest;
  return Object.hash(runtimeType,_this.enabled,const DeepCollectionEquality().hash(_this.switchOff),const DeepCollectionEquality().hash(_this.switchOn));
}

@override
String toString() {
  final _this = this as UpdateAgentSettingsRequest;
  return 'UpdateAgentSettingsRequest(enabled: ${_this.enabled}, switchOff: ${_this.switchOff}, switchOn: ${_this.switchOn})';
}


}

/// @nodoc
abstract mixin class $UpdateAgentSettingsRequestCopyWith<$Res>  {
  factory $UpdateAgentSettingsRequestCopyWith(UpdateAgentSettingsRequest value, $Res Function(UpdateAgentSettingsRequest) _then) = _$UpdateAgentSettingsRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(disallowNullValue: true, includeIfNull: false) bool? enabled,@JsonKey(name: "switch_off", disallowNullValue: true, includeIfNull: false, fromJson: UpdateAgentSettingsRequest._read_switchOff, toJson: UpdateAgentSettingsRequest._write_switchOff) List<AgentToolName>? switchOff,@JsonKey(name: "switch_on", disallowNullValue: true, includeIfNull: false, fromJson: UpdateAgentSettingsRequest._read_switchOn, toJson: UpdateAgentSettingsRequest._write_switchOn) List<AgentToolName>? switchOn
});




}
/// @nodoc
class _$UpdateAgentSettingsRequestCopyWithImpl<$Res>
    implements $UpdateAgentSettingsRequestCopyWith<$Res> {
  _$UpdateAgentSettingsRequestCopyWithImpl(this._self, this._then);

  final UpdateAgentSettingsRequest _self;
  final $Res Function(UpdateAgentSettingsRequest) _then;

/// Create a copy of UpdateAgentSettingsRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? enabled = freezed,Object? switchOff = freezed,Object? switchOn = freezed,}) {
  return _then(UpdateAgentSettingsRequest(
enabled: freezed == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool?,switchOff: freezed == switchOff ? _self.switchOff : switchOff // ignore: cast_nullable_to_non_nullable
as List<AgentToolName>?,switchOn: freezed == switchOn ? _self.switchOn : switchOn // ignore: cast_nullable_to_non_nullable
as List<AgentToolName>?,
  ));
}

}


/// Adds pattern-matching-related methods to [UpdateAgentSettingsRequest].
extension UpdateAgentSettingsRequestPatterns on UpdateAgentSettingsRequest {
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
