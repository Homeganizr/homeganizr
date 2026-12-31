// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'turn_off_member_two_step_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TurnOffMemberTwoStepRequest {


/// Create a copy of TurnOffMemberTwoStepRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TurnOffMemberTwoStepRequestCopyWith<TurnOffMemberTwoStepRequest> get copyWith => _$TurnOffMemberTwoStepRequestCopyWithImpl<TurnOffMemberTwoStepRequest>(this as TurnOffMemberTwoStepRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TurnOffMemberTwoStepRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TurnOffMemberTwoStepRequest&&(identical(other.password, _this.password) || other.password == _this.password));
}


@override
int get hashCode {
  final _this = this as TurnOffMemberTwoStepRequest;
  return Object.hash(runtimeType,_this.password);
}



}

/// @nodoc
abstract mixin class $TurnOffMemberTwoStepRequestCopyWith<$Res>  {
  factory $TurnOffMemberTwoStepRequestCopyWith(TurnOffMemberTwoStepRequest value, $Res Function(TurnOffMemberTwoStepRequest) _then) = _$TurnOffMemberTwoStepRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: TurnOffMemberTwoStepRequest._read_password, toJson: TurnOffMemberTwoStepRequest._write_password) PasswordAgain password
});


$PasswordAgainCopyWith<$Res> get password;

}
/// @nodoc
class _$TurnOffMemberTwoStepRequestCopyWithImpl<$Res>
    implements $TurnOffMemberTwoStepRequestCopyWith<$Res> {
  _$TurnOffMemberTwoStepRequestCopyWithImpl(this._self, this._then);

  final TurnOffMemberTwoStepRequest _self;
  final $Res Function(TurnOffMemberTwoStepRequest) _then;

/// Create a copy of TurnOffMemberTwoStepRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? password = null,}) {
  return _then(TurnOffMemberTwoStepRequest(
password: null == password ? _self.password : password // ignore: cast_nullable_to_non_nullable
as PasswordAgain,
  ));
}
/// Create a copy of TurnOffMemberTwoStepRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PasswordAgainCopyWith<$Res> get password {
  
  return $PasswordAgainCopyWith<$Res>(_self.password, (value) {
    return _then(_self.copyWith(password: value));
  });
}
}


/// Adds pattern-matching-related methods to [TurnOffMemberTwoStepRequest].
extension TurnOffMemberTwoStepRequestPatterns on TurnOffMemberTwoStepRequest {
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
