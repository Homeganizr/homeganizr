// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'rename_place_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$RenamePlaceRequest {


/// Create a copy of RenamePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RenamePlaceRequestCopyWith<RenamePlaceRequest> get copyWith => _$RenamePlaceRequestCopyWithImpl<RenamePlaceRequest>(this as RenamePlaceRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as RenamePlaceRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RenamePlaceRequest&&(identical(other.name, _this.name) || other.name == _this.name));
}


@override
int get hashCode {
  final _this = this as RenamePlaceRequest;
  return Object.hash(runtimeType,_this.name);
}

@override
String toString() {
  final _this = this as RenamePlaceRequest;
  return 'RenamePlaceRequest(name: ${_this.name})';
}


}

/// @nodoc
abstract mixin class $RenamePlaceRequestCopyWith<$Res>  {
  factory $RenamePlaceRequestCopyWith(RenamePlaceRequest value, $Res Function(RenamePlaceRequest) _then) = _$RenamePlaceRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: RenamePlaceRequest._read_name, toJson: RenamePlaceRequest._write_name) PlaceName name
});


$PlaceNameCopyWith<$Res> get name;

}
/// @nodoc
class _$RenamePlaceRequestCopyWithImpl<$Res>
    implements $RenamePlaceRequestCopyWith<$Res> {
  _$RenamePlaceRequestCopyWithImpl(this._self, this._then);

  final RenamePlaceRequest _self;
  final $Res Function(RenamePlaceRequest) _then;

/// Create a copy of RenamePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,}) {
  return _then(RenamePlaceRequest(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as PlaceName,
  ));
}
/// Create a copy of RenamePlaceRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaceNameCopyWith<$Res> get name {
  
  return $PlaceNameCopyWith<$Res>(_self.name, (value) {
    return _then(_self.copyWith(name: value));
  });
}
}


/// Adds pattern-matching-related methods to [RenamePlaceRequest].
extension RenamePlaceRequestPatterns on RenamePlaceRequest {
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
