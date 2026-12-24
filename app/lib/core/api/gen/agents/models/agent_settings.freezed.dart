// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'agent_settings.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AgentSettings {


/// Create a copy of AgentSettings
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AgentSettingsCopyWith<AgentSettings> get copyWith => _$AgentSettingsCopyWithImpl<AgentSettings>(this as AgentSettings, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as AgentSettings;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentSettings&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled)&&(identical(other.version, _this.version) || other.version == _this.version)&&const DeepCollectionEquality().equals(other.disabledTools, _this.disabledTools)&&const DeepCollectionEquality().equals(other.tools, _this.tools)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as AgentSettings;
  return Object.hash(runtimeType,_this.enabled,_this.version,const DeepCollectionEquality().hash(_this.disabledTools),const DeepCollectionEquality().hash(_this.tools),const DeepCollectionEquality().hash(_this.additionalProperties));
}

@override
String toString() {
  final _this = this as AgentSettings;
  return 'AgentSettings(enabled: ${_this.enabled}, version: ${_this.version}, disabledTools: ${_this.disabledTools}, tools: ${_this.tools}, additionalProperties: ${_this.additionalProperties})';
}


}

/// @nodoc
abstract mixin class $AgentSettingsCopyWith<$Res>  {
  factory $AgentSettingsCopyWith(AgentSettings value, $Res Function(AgentSettings) _then) = _$AgentSettingsCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) bool enabled,@JsonKey(required: true, disallowNullValue: true, fromJson: AgentSettings._read_version, toJson: AgentSettings._write_version) int version,@JsonKey(name: "disabled_tools", required: true, disallowNullValue: true, fromJson: AgentSettings._read_disabledTools, toJson: AgentSettings._write_disabledTools) List<AgentToolName> disabledTools,@JsonKey(required: true, disallowNullValue: true) List<AgentTool> tools,@JsonKey(readValue: AgentSettings._extras, fromJson: AgentSettings._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});




}
/// @nodoc
class _$AgentSettingsCopyWithImpl<$Res>
    implements $AgentSettingsCopyWith<$Res> {
  _$AgentSettingsCopyWithImpl(this._self, this._then);

  final AgentSettings _self;
  final $Res Function(AgentSettings) _then;

/// Create a copy of AgentSettings
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? enabled = null,Object? version = null,Object? disabledTools = null,Object? tools = null,Object? additionalProperties = null,}) {
  return _then(AgentSettings(
enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,disabledTools: null == disabledTools ? _self.disabledTools : disabledTools // ignore: cast_nullable_to_non_nullable
as List<AgentToolName>,tools: null == tools ? _self.tools : tools // ignore: cast_nullable_to_non_nullable
as List<AgentTool>,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}

}


/// Adds pattern-matching-related methods to [AgentSettings].
extension AgentSettingsPatterns on AgentSettings {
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
