// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'create_place_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CreatePlaceRequest {


/// Create a copy of CreatePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreatePlaceRequestCopyWith<CreatePlaceRequest> get copyWith => _$CreatePlaceRequestCopyWithImpl<CreatePlaceRequest>(this as CreatePlaceRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as CreatePlaceRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreatePlaceRequest&&(identical(other.parentId, _this.parentId) || other.parentId == _this.parentId)&&(identical(other.name, _this.name) || other.name == _this.name));
}


@override
int get hashCode {
  final _this = this as CreatePlaceRequest;
  return Object.hash(runtimeType,_this.parentId,_this.name);
}

@override
String toString() {
  final _this = this as CreatePlaceRequest;
  return 'CreatePlaceRequest(parentId: ${_this.parentId}, name: ${_this.name})';
}


}

/// @nodoc
abstract mixin class $CreatePlaceRequestCopyWith<$Res>  {
  factory $CreatePlaceRequestCopyWith(CreatePlaceRequest value, $Res Function(CreatePlaceRequest) _then) = _$CreatePlaceRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: "parent_id", required: true, disallowNullValue: true) String parentId,@JsonKey(required: true, fromJson: CreatePlaceRequest._read_name, toJson: CreatePlaceRequest._write_name) PlaceName name
});


$PlaceNameCopyWith<$Res> get name;

}
/// @nodoc
class _$CreatePlaceRequestCopyWithImpl<$Res>
    implements $CreatePlaceRequestCopyWith<$Res> {
  _$CreatePlaceRequestCopyWithImpl(this._self, this._then);

  final CreatePlaceRequest _self;
  final $Res Function(CreatePlaceRequest) _then;

/// Create a copy of CreatePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? parentId = null,Object? name = null,}) {
  return _then(CreatePlaceRequest(
parentId: null == parentId ? _self.parentId : parentId // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as PlaceName,
  ));
}
/// Create a copy of CreatePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaceNameCopyWith<$Res> get name {
  
  return $PlaceNameCopyWith<$Res>(_self.name, (value) {
    return _then(_self.copyWith(name: value));
  });
}
}


/// Adds pattern-matching-related methods to [CreatePlaceRequest].
extension CreatePlaceRequestPatterns on CreatePlaceRequest {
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
