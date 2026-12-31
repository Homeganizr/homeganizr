// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'demo.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Demo {


/// Create a copy of Demo
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DemoCopyWith<Demo> get copyWith => _$DemoCopyWithImpl<Demo>(this as Demo, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Demo;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Demo&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.resetsAt, _this.resetsAt) || other.resetsAt == _this.resetsAt)&&(identical(other.signIn, _this.signIn) || other.signIn == _this.signIn)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as Demo;
  return Object.hash(runtimeType,_this.kind,_this.resetsAt,_this.signIn,const DeepCollectionEquality().hash(_this.additionalProperties));
}



}

/// @nodoc
abstract mixin class $DemoCopyWith<$Res>  {
  factory $DemoCopyWith(Demo value, $Res Function(Demo) _then) = _$DemoCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true, fromJson: Demo._read_kind, toJson: Demo._write_kind) DemoKind kind,@JsonKey(name: "resets_at", required: true, disallowNullValue: true, fromJson: Demo._read_resetsAt, toJson: Demo._write_resetsAt) DateTime resetsAt,@JsonKey(name: "sign_in", disallowNullValue: true, includeIfNull: false) DemoSignIn? signIn,@JsonKey(readValue: Demo._extras, fromJson: Demo._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$DemoSignInCopyWith<$Res>? get signIn;

}
/// @nodoc
class _$DemoCopyWithImpl<$Res>
    implements $DemoCopyWith<$Res> {
  _$DemoCopyWithImpl(this._self, this._then);

  final Demo _self;
  final $Res Function(Demo) _then;

/// Create a copy of Demo
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? kind = null,Object? resetsAt = null,Object? signIn = freezed,Object? additionalProperties = null,}) {
  return _then(Demo(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as DemoKind,resetsAt: null == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime,signIn: freezed == signIn ? _self.signIn : signIn // ignore: cast_nullable_to_non_nullable
as DemoSignIn?,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of Demo
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DemoSignInCopyWith<$Res>? get signIn {
    if (_self.signIn == null) {
    return null;
  }

  return $DemoSignInCopyWith<$Res>(_self.signIn!, (value) {
    return _then(_self.copyWith(signIn: value));
  });
}
}


/// Adds pattern-matching-related methods to [Demo].
extension DemoPatterns on Demo {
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
