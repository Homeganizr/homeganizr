// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'update_item_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$UpdateItemRequest {


/// Create a copy of UpdateItemRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UpdateItemRequestCopyWith<UpdateItemRequest> get copyWith => _$UpdateItemRequestCopyWithImpl<UpdateItemRequest>(this as UpdateItemRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UpdateItemRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UpdateItemRequest&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.notes, _this.notes) || other.notes == _this.notes)&&(identical(other.quantity, _this.quantity) || other.quantity == _this.quantity)&&(identical(other.minimum, _this.minimum) || other.minimum == _this.minimum)&&(identical(other.expiresOn, _this.expiresOn) || other.expiresOn == _this.expiresOn)&&(identical(other.noQuantity, _this.noQuantity) || other.noQuantity == _this.noQuantity)&&(identical(other.noMinimum, _this.noMinimum) || other.noMinimum == _this.noMinimum)&&(identical(other.noExpiry, _this.noExpiry) || other.noExpiry == _this.noExpiry));
}


@override
int get hashCode {
  final _this = this as UpdateItemRequest;
  return Object.hash(runtimeType,_this.name,_this.notes,_this.quantity,_this.minimum,_this.expiresOn,_this.noQuantity,_this.noMinimum,_this.noExpiry);
}

@override
String toString() {
  final _this = this as UpdateItemRequest;
  return 'UpdateItemRequest(name: ${_this.name}, notes: ${_this.notes}, quantity: ${_this.quantity}, minimum: ${_this.minimum}, expiresOn: ${_this.expiresOn}, noQuantity: ${_this.noQuantity}, noMinimum: ${_this.noMinimum}, noExpiry: ${_this.noExpiry})';
}


}

/// @nodoc
abstract mixin class $UpdateItemRequestCopyWith<$Res>  {
  factory $UpdateItemRequestCopyWith(UpdateItemRequest value, $Res Function(UpdateItemRequest) _then) = _$UpdateItemRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(explicitJsonNullWhenNonNullField: true, fromJson: UpdateItemRequest._read_name, toJson: UpdateItemRequest._write_name) ItemName? name,@JsonKey(explicitJsonNullWhenNonNullField: true, fromJson: UpdateItemRequest._read_notes, toJson: UpdateItemRequest._write_notes) ItemNotes? notes,@JsonKey(disallowNullValue: true, includeIfNull: false, fromJson: UpdateItemRequest._read_quantity, toJson: UpdateItemRequest._write_quantity) int? quantity,@JsonKey(disallowNullValue: true, includeIfNull: false, fromJson: UpdateItemRequest._read_minimum, toJson: UpdateItemRequest._write_minimum) int? minimum,@JsonKey(name: "expires_on", disallowNullValue: true, includeIfNull: false) String? expiresOn,@JsonKey(name: "no_quantity", disallowNullValue: true, includeIfNull: false) bool? noQuantity,@JsonKey(name: "no_minimum", disallowNullValue: true, includeIfNull: false) bool? noMinimum,@JsonKey(name: "no_expiry", disallowNullValue: true, includeIfNull: false) bool? noExpiry
});


$ItemNameCopyWith<$Res>? get name;$ItemNotesCopyWith<$Res>? get notes;

}
/// @nodoc
class _$UpdateItemRequestCopyWithImpl<$Res>
    implements $UpdateItemRequestCopyWith<$Res> {
  _$UpdateItemRequestCopyWithImpl(this._self, this._then);

  final UpdateItemRequest _self;
  final $Res Function(UpdateItemRequest) _then;

/// Create a copy of UpdateItemRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = freezed,Object? notes = freezed,Object? quantity = freezed,Object? minimum = freezed,Object? expiresOn = freezed,Object? noQuantity = freezed,Object? noMinimum = freezed,Object? noExpiry = freezed,}) {
  return _then(UpdateItemRequest(
name: freezed == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as ItemName?,notes: freezed == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as ItemNotes?,quantity: freezed == quantity ? _self.quantity : quantity // ignore: cast_nullable_to_non_nullable
as int?,minimum: freezed == minimum ? _self.minimum : minimum // ignore: cast_nullable_to_non_nullable
as int?,expiresOn: freezed == expiresOn ? _self.expiresOn : expiresOn // ignore: cast_nullable_to_non_nullable
as String?,noQuantity: freezed == noQuantity ? _self.noQuantity : noQuantity // ignore: cast_nullable_to_non_nullable
as bool?,noMinimum: freezed == noMinimum ? _self.noMinimum : noMinimum // ignore: cast_nullable_to_non_nullable
as bool?,noExpiry: freezed == noExpiry ? _self.noExpiry : noExpiry // ignore: cast_nullable_to_non_nullable
as bool?,
  ));
}
/// Create a copy of UpdateItemRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ItemNameCopyWith<$Res>? get name {
    if (_self.name == null) {
    return null;
  }

  return $ItemNameCopyWith<$Res>(_self.name!, (value) {
    return _then(_self.copyWith(name: value));
  });
}/// Create a copy of UpdateItemRequest
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ItemNotesCopyWith<$Res>? get notes {
    if (_self.notes == null) {
    return null;
  }

  return $ItemNotesCopyWith<$Res>(_self.notes!, (value) {
    return _then(_self.copyWith(notes: value));
  });
}
}


/// Adds pattern-matching-related methods to [UpdateItemRequest].
extension UpdateItemRequestPatterns on UpdateItemRequest {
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
