// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'item_detail.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ItemDetail {


/// Create a copy of ItemDetail
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ItemDetailCopyWith<ItemDetail> get copyWith => _$ItemDetailCopyWithImpl<ItemDetail>(this as ItemDetail, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ItemDetail;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ItemDetail&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.placeId, _this.placeId) || other.placeId == _this.placeId)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.notes, _this.notes) || other.notes == _this.notes)&&(identical(other.quantity, _this.quantity) || other.quantity == _this.quantity)&&(identical(other.minimum, _this.minimum) || other.minimum == _this.minimum)&&(identical(other.expiresOn, _this.expiresOn) || other.expiresOn == _this.expiresOn)&&(identical(other.picture, _this.picture) || other.picture == _this.picture)&&const DeepCollectionEquality().equals(other.tasks, _this.tasks)&&(identical(other.moreTasks, _this.moreTasks) || other.moreTasks == _this.moreTasks)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as ItemDetail;
  return Object.hash(runtimeType,_this.id,_this.placeId,_this.name,_this.notes,_this.quantity,_this.minimum,_this.expiresOn,_this.picture,const DeepCollectionEquality().hash(_this.tasks),_this.moreTasks,const DeepCollectionEquality().hash(_this.additionalProperties));
}



}

/// @nodoc
abstract mixin class $ItemDetailCopyWith<$Res>  {
  factory $ItemDetailCopyWith(ItemDetail value, $Res Function(ItemDetail) _then) = _$ItemDetailCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String id,@JsonKey(name: "place_id", required: true, disallowNullValue: true) String placeId,@JsonKey(required: true, disallowNullValue: true) String name,@JsonKey(disallowNullValue: true, includeIfNull: false) String? notes,@JsonKey(disallowNullValue: true, includeIfNull: false, fromJson: ItemDetail._read_quantity, toJson: ItemDetail._write_quantity) int? quantity,@JsonKey(disallowNullValue: true, includeIfNull: false, fromJson: ItemDetail._read_minimum, toJson: ItemDetail._write_minimum) int? minimum,@JsonKey(name: "expires_on", disallowNullValue: true, includeIfNull: false) String? expiresOn,@JsonKey(disallowNullValue: true, includeIfNull: false) Picture? picture,@JsonKey(required: true, disallowNullValue: true) List<ItemTask> tasks,@JsonKey(name: "more_tasks", required: true, disallowNullValue: true) bool moreTasks,@JsonKey(readValue: ItemDetail._extras, fromJson: ItemDetail._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$PictureCopyWith<$Res>? get picture;

}
/// @nodoc
class _$ItemDetailCopyWithImpl<$Res>
    implements $ItemDetailCopyWith<$Res> {
  _$ItemDetailCopyWithImpl(this._self, this._then);

  final ItemDetail _self;
  final $Res Function(ItemDetail) _then;

/// Create a copy of ItemDetail
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? placeId = null,Object? name = null,Object? notes = freezed,Object? quantity = freezed,Object? minimum = freezed,Object? expiresOn = freezed,Object? picture = freezed,Object? tasks = null,Object? moreTasks = null,Object? additionalProperties = null,}) {
  return _then(ItemDetail(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,placeId: null == placeId ? _self.placeId : placeId // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,notes: freezed == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as String?,quantity: freezed == quantity ? _self.quantity : quantity // ignore: cast_nullable_to_non_nullable
as int?,minimum: freezed == minimum ? _self.minimum : minimum // ignore: cast_nullable_to_non_nullable
as int?,expiresOn: freezed == expiresOn ? _self.expiresOn : expiresOn // ignore: cast_nullable_to_non_nullable
as String?,picture: freezed == picture ? _self.picture : picture // ignore: cast_nullable_to_non_nullable
as Picture?,tasks: null == tasks ? _self.tasks : tasks // ignore: cast_nullable_to_non_nullable
as List<ItemTask>,moreTasks: null == moreTasks ? _self.moreTasks : moreTasks // ignore: cast_nullable_to_non_nullable
as bool,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of ItemDetail
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PictureCopyWith<$Res>? get picture {
    if (_self.picture == null) {
    return null;
  }

  return $PictureCopyWith<$Res>(_self.picture!, (value) {
    return _then(_self.copyWith(picture: value));
  });
}
}


/// Adds pattern-matching-related methods to [ItemDetail].
extension ItemDetailPatterns on ItemDetail {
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
