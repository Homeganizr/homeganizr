// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'change_my_password_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ChangeMyPasswordRequest {


/// Create a copy of ChangeMyPasswordRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChangeMyPasswordRequestCopyWith<ChangeMyPasswordRequest> get copyWith => _$ChangeMyPasswordRequestCopyWithImpl<ChangeMyPasswordRequest>(this as ChangeMyPasswordRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChangeMyPasswordRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChangeMyPasswordRequest&&(identical(other.password, _this.password) || other.password == _this.password)&&(identical(other.newPassword, _this.newPassword) || other.newPassword == _this.newPassword));
}


@override
int get hashCode {
  final _this = this as ChangeMyPasswordRequest;
  return Object.hash(runtimeType,_this.password,_this.newPassword);
}



}

/// @nodoc
abstract mixin class $ChangeMyPasswordRequestCopyWith<$Res>  {
  factory $ChangeMyPasswordRequestCopyWith(ChangeMyPasswordRequest value, $Res Function(ChangeMyPasswordRequest) _then) = _$ChangeMyPasswordRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: ChangeMyPasswordRequest._read_password, toJson: ChangeMyPasswordRequest._write_password) PasswordAgain password,@JsonKey(name: "new_password", required: true, disallowNullValue: true) String newPassword
});


$PasswordAgainCopyWith<$Res> get password;

}
/// @nodoc
class _$ChangeMyPasswordRequestCopyWithImpl<$Res>
    implements $ChangeMyPasswordRequestCopyWith<$Res> {
  _$ChangeMyPasswordRequestCopyWithImpl(this._self, this._then);

  final ChangeMyPasswordRequest _self;
  final $Res Function(ChangeMyPasswordRequest) _then;

/// Create a copy of ChangeMyPasswordRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? password = null,Object? newPassword = null,}) {
  return _then(ChangeMyPasswordRequest(
password: null == password ? _self.password : password // ignore: cast_nullable_to_non_nullable
as PasswordAgain,newPassword: null == newPassword ? _self.newPassword : newPassword // ignore: cast_nullable_to_non_nullable
as String,
  ));
}
/// Create a copy of ChangeMyPasswordRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PasswordAgainCopyWith<$Res> get password {
  
  return $PasswordAgainCopyWith<$Res>(_self.password, (value) {
    return _then(_self.copyWith(password: value));
  });
}
}


/// Adds pattern-matching-related methods to [ChangeMyPasswordRequest].
extension ChangeMyPasswordRequestPatterns on ChangeMyPasswordRequest {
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
