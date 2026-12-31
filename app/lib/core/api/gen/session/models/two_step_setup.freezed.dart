// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'two_step_setup.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TwoStepSetup {


/// Create a copy of TwoStepSetup
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TwoStepSetupCopyWith<TwoStepSetup> get copyWith => _$TwoStepSetupCopyWithImpl<TwoStepSetup>(this as TwoStepSetup, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TwoStepSetup;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TwoStepSetup&&(identical(other.secret, _this.secret) || other.secret == _this.secret)&&(identical(other.uri, _this.uri) || other.uri == _this.uri)&&(identical(other.expiresAt, _this.expiresAt) || other.expiresAt == _this.expiresAt)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as TwoStepSetup;
  return Object.hash(runtimeType,_this.secret,_this.uri,_this.expiresAt,const DeepCollectionEquality().hash(_this.additionalProperties));
}



}

/// @nodoc
abstract mixin class $TwoStepSetupCopyWith<$Res>  {
  factory $TwoStepSetupCopyWith(TwoStepSetup value, $Res Function(TwoStepSetup) _then) = _$TwoStepSetupCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String secret,@JsonKey(required: true, disallowNullValue: true) String uri,@JsonKey(name: "expires_at", required: true, disallowNullValue: true, fromJson: TwoStepSetup._read_expiresAt, toJson: TwoStepSetup._write_expiresAt) DateTime expiresAt,@JsonKey(readValue: TwoStepSetup._extras, fromJson: TwoStepSetup._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});




}
/// @nodoc
class _$TwoStepSetupCopyWithImpl<$Res>
    implements $TwoStepSetupCopyWith<$Res> {
  _$TwoStepSetupCopyWithImpl(this._self, this._then);

  final TwoStepSetup _self;
  final $Res Function(TwoStepSetup) _then;

/// Create a copy of TwoStepSetup
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? secret = null,Object? uri = null,Object? expiresAt = null,Object? additionalProperties = null,}) {
  return _then(TwoStepSetup(
secret: null == secret ? _self.secret : secret // ignore: cast_nullable_to_non_nullable
as String,uri: null == uri ? _self.uri : uri // ignore: cast_nullable_to_non_nullable
as String,expiresAt: null == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}

}


/// Adds pattern-matching-related methods to [TwoStepSetup].
extension TwoStepSetupPatterns on TwoStepSetup {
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
