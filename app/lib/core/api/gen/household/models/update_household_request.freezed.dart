// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'update_household_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$UpdateHouseholdRequest {


/// Create a copy of UpdateHouseholdRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UpdateHouseholdRequestCopyWith<UpdateHouseholdRequest> get copyWith => _$UpdateHouseholdRequestCopyWithImpl<UpdateHouseholdRequest>(this as UpdateHouseholdRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UpdateHouseholdRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UpdateHouseholdRequest&&(identical(other.timeZone, _this.timeZone) || other.timeZone == _this.timeZone));
}


@override
int get hashCode {
  final _this = this as UpdateHouseholdRequest;
  return Object.hash(runtimeType,_this.timeZone);
}

@override
String toString() {
  final _this = this as UpdateHouseholdRequest;
  return 'UpdateHouseholdRequest(timeZone: ${_this.timeZone})';
}


}

/// @nodoc
abstract mixin class $UpdateHouseholdRequestCopyWith<$Res>  {
  factory $UpdateHouseholdRequestCopyWith(UpdateHouseholdRequest value, $Res Function(UpdateHouseholdRequest) _then) = _$UpdateHouseholdRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: "time_zone", required: true, disallowNullValue: true) String timeZone
});




}
/// @nodoc
class _$UpdateHouseholdRequestCopyWithImpl<$Res>
    implements $UpdateHouseholdRequestCopyWith<$Res> {
  _$UpdateHouseholdRequestCopyWithImpl(this._self, this._then);

  final UpdateHouseholdRequest _self;
  final $Res Function(UpdateHouseholdRequest) _then;

/// Create a copy of UpdateHouseholdRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? timeZone = null,}) {
  return _then(UpdateHouseholdRequest(
timeZone: null == timeZone ? _self.timeZone : timeZone // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [UpdateHouseholdRequest].
extension UpdateHouseholdRequestPatterns on UpdateHouseholdRequest {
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
