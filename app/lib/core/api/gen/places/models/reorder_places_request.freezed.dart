// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'reorder_places_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ReorderPlacesRequest {


/// Create a copy of ReorderPlacesRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ReorderPlacesRequestCopyWith<ReorderPlacesRequest> get copyWith => _$ReorderPlacesRequestCopyWithImpl<ReorderPlacesRequest>(this as ReorderPlacesRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ReorderPlacesRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ReorderPlacesRequest&&const DeepCollectionEquality().equals(other.placeIds, _this.placeIds));
}


@override
int get hashCode {
  final _this = this as ReorderPlacesRequest;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.placeIds));
}

@override
String toString() {
  final _this = this as ReorderPlacesRequest;
  return 'ReorderPlacesRequest(placeIds: ${_this.placeIds})';
}


}

/// @nodoc
abstract mixin class $ReorderPlacesRequestCopyWith<$Res>  {
  factory $ReorderPlacesRequestCopyWith(ReorderPlacesRequest value, $Res Function(ReorderPlacesRequest) _then) = _$ReorderPlacesRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: "place_ids", required: true, disallowNullValue: true) List<String> placeIds
});




}
/// @nodoc
class _$ReorderPlacesRequestCopyWithImpl<$Res>
    implements $ReorderPlacesRequestCopyWith<$Res> {
  _$ReorderPlacesRequestCopyWithImpl(this._self, this._then);

  final ReorderPlacesRequest _self;
  final $Res Function(ReorderPlacesRequest) _then;

/// Create a copy of ReorderPlacesRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? placeIds = null,}) {
  return _then(ReorderPlacesRequest(
placeIds: null == placeIds ? _self.placeIds : placeIds // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [ReorderPlacesRequest].
extension ReorderPlacesRequestPatterns on ReorderPlacesRequest {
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
