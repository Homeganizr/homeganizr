// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'paused_task.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PausedTask {


/// Create a copy of PausedTask
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PausedTaskCopyWith<PausedTask> get copyWith => _$PausedTaskCopyWithImpl<PausedTask>(this as PausedTask, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as PausedTask;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PausedTask&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.schedule, _this.schedule) || other.schedule == _this.schedule)&&(identical(other.assignee, _this.assignee) || other.assignee == _this.assignee)&&(identical(other.room, _this.room) || other.room == _this.room)&&(identical(other.place, _this.place) || other.place == _this.place)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as PausedTask;
  return Object.hash(runtimeType,_this.id,_this.title,_this.schedule,_this.assignee,_this.room,_this.place,const DeepCollectionEquality().hash(_this.additionalProperties));
}

@override
String toString() {
  final _this = this as PausedTask;
  return 'PausedTask(id: ${_this.id}, title: ${_this.title}, schedule: ${_this.schedule}, assignee: ${_this.assignee}, room: ${_this.room}, place: ${_this.place}, additionalProperties: ${_this.additionalProperties})';
}


}

/// @nodoc
abstract mixin class $PausedTaskCopyWith<$Res>  {
  factory $PausedTaskCopyWith(PausedTask value, $Res Function(PausedTask) _then) = _$PausedTaskCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String id,@JsonKey(required: true, disallowNullValue: true) String title,@JsonKey(required: true, disallowNullValue: true) TaskSchedule schedule,@JsonKey(disallowNullValue: true, includeIfNull: false) HouseholdMember? assignee,@JsonKey(disallowNullValue: true, includeIfNull: false) Room? room,@JsonKey(disallowNullValue: true, includeIfNull: false) TaskPlace? place,@JsonKey(readValue: PausedTask._extras, fromJson: PausedTask._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$HouseholdMemberCopyWith<$Res>? get assignee;$RoomCopyWith<$Res>? get room;$TaskPlaceCopyWith<$Res>? get place;

}
/// @nodoc
class _$PausedTaskCopyWithImpl<$Res>
    implements $PausedTaskCopyWith<$Res> {
  _$PausedTaskCopyWithImpl(this._self, this._then);

  final PausedTask _self;
  final $Res Function(PausedTask) _then;

/// Create a copy of PausedTask
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? schedule = null,Object? assignee = freezed,Object? room = freezed,Object? place = freezed,Object? additionalProperties = null,}) {
  return _then(PausedTask(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,schedule: null == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as TaskSchedule,assignee: freezed == assignee ? _self.assignee : assignee // ignore: cast_nullable_to_non_nullable
as HouseholdMember?,room: freezed == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as Room?,place: freezed == place ? _self.place : place // ignore: cast_nullable_to_non_nullable
as TaskPlace?,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of PausedTask
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$HouseholdMemberCopyWith<$Res>? get assignee {
    if (_self.assignee == null) {
    return null;
  }

  return $HouseholdMemberCopyWith<$Res>(_self.assignee!, (value) {
    return _then(_self.copyWith(assignee: value));
  });
}/// Create a copy of PausedTask
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$RoomCopyWith<$Res>? get room {
    if (_self.room == null) {
    return null;
  }

  return $RoomCopyWith<$Res>(_self.room!, (value) {
    return _then(_self.copyWith(room: value));
  });
}/// Create a copy of PausedTask
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TaskPlaceCopyWith<$Res>? get place {
    if (_self.place == null) {
    return null;
  }

  return $TaskPlaceCopyWith<$Res>(_self.place!, (value) {
    return _then(_self.copyWith(place: value));
  });
}
}


/// Adds pattern-matching-related methods to [PausedTask].
extension PausedTaskPatterns on PausedTask {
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
