// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'request_my_email_change_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$RequestMyEmailChangeRequest {


/// Create a copy of RequestMyEmailChangeRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RequestMyEmailChangeRequestCopyWith<RequestMyEmailChangeRequest> get copyWith => _$RequestMyEmailChangeRequestCopyWithImpl<RequestMyEmailChangeRequest>(this as RequestMyEmailChangeRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as RequestMyEmailChangeRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RequestMyEmailChangeRequest&&(identical(other.password, _this.password) || other.password == _this.password)&&(identical(other.email, _this.email) || other.email == _this.email));
}


@override
int get hashCode {
  final _this = this as RequestMyEmailChangeRequest;
  return Object.hash(runtimeType,_this.password,_this.email);
}



}

/// @nodoc
abstract mixin class $RequestMyEmailChangeRequestCopyWith<$Res>  {
  factory $RequestMyEmailChangeRequestCopyWith(RequestMyEmailChangeRequest value, $Res Function(RequestMyEmailChangeRequest) _then) = _$RequestMyEmailChangeRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: RequestMyEmailChangeRequest._read_password, toJson: RequestMyEmailChangeRequest._write_password) PasswordAgain password,@JsonKey(required: true, disallowNullValue: true) String email
});


$PasswordAgainCopyWith<$Res> get password;

}
/// @nodoc
class _$RequestMyEmailChangeRequestCopyWithImpl<$Res>
    implements $RequestMyEmailChangeRequestCopyWith<$Res> {
  _$RequestMyEmailChangeRequestCopyWithImpl(this._self, this._then);

  final RequestMyEmailChangeRequest _self;
  final $Res Function(RequestMyEmailChangeRequest) _then;

/// Create a copy of RequestMyEmailChangeRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? password = null,Object? email = null,}) {
  return _then(RequestMyEmailChangeRequest(
password: null == password ? _self.password : password // ignore: cast_nullable_to_non_nullable
as PasswordAgain,email: null == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String,
  ));
}
/// Create a copy of RequestMyEmailChangeRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PasswordAgainCopyWith<$Res> get password {
  
  return $PasswordAgainCopyWith<$Res>(_self.password, (value) {
    return _then(_self.copyWith(password: value));
  });
}
}


/// Adds pattern-matching-related methods to [RequestMyEmailChangeRequest].
extension RequestMyEmailChangeRequestPatterns on RequestMyEmailChangeRequest {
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
