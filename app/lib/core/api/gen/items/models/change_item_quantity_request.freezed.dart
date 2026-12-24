// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'change_item_quantity_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ChangeItemQuantityRequest {


/// Create a copy of ChangeItemQuantityRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChangeItemQuantityRequestCopyWith<ChangeItemQuantityRequest> get copyWith => _$ChangeItemQuantityRequestCopyWithImpl<ChangeItemQuantityRequest>(this as ChangeItemQuantityRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChangeItemQuantityRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChangeItemQuantityRequest&&(identical(other.delta, _this.delta) || other.delta == _this.delta));
}


@override
int get hashCode {
  final _this = this as ChangeItemQuantityRequest;
  return Object.hash(runtimeType,_this.delta);
}

@override
String toString() {
  final _this = this as ChangeItemQuantityRequest;
  return 'ChangeItemQuantityRequest(delta: ${_this.delta})';
}


}

/// @nodoc
abstract mixin class $ChangeItemQuantityRequestCopyWith<$Res>  {
  factory $ChangeItemQuantityRequestCopyWith(ChangeItemQuantityRequest value, $Res Function(ChangeItemQuantityRequest) _then) = _$ChangeItemQuantityRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true, fromJson: ChangeItemQuantityRequest._read_delta, toJson: ChangeItemQuantityRequest._write_delta) int delta
});




}
/// @nodoc
class _$ChangeItemQuantityRequestCopyWithImpl<$Res>
    implements $ChangeItemQuantityRequestCopyWith<$Res> {
  _$ChangeItemQuantityRequestCopyWithImpl(this._self, this._then);

  final ChangeItemQuantityRequest _self;
  final $Res Function(ChangeItemQuantityRequest) _then;

/// Create a copy of ChangeItemQuantityRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? delta = null,}) {
  return _then(ChangeItemQuantityRequest(
delta: null == delta ? _self.delta : delta // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [ChangeItemQuantityRequest].
extension ChangeItemQuantityRequestPatterns on ChangeItemQuantityRequest {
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
