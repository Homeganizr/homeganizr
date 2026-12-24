// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'now_entry.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$NowEntry {


/// Create a copy of NowEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NowEntryCopyWith<NowEntry> get copyWith => _$NowEntryCopyWithImpl<NowEntry>(this as NowEntry, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as NowEntry;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NowEntry&&(identical(other.occurrenceId, _this.occurrenceId) || other.occurrenceId == _this.occurrenceId)&&(identical(other.taskId, _this.taskId) || other.taskId == _this.taskId)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.schedule, _this.schedule) || other.schedule == _this.schedule)&&(identical(other.date, _this.date) || other.date == _this.date)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&(identical(other.assignee, _this.assignee) || other.assignee == _this.assignee)&&(identical(other.room, _this.room) || other.room == _this.room)&&(identical(other.place, _this.place) || other.place == _this.place)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as NowEntry;
  return Object.hash(runtimeType,_this.occurrenceId,_this.taskId,_this.title,_this.schedule,_this.date,_this.timeOfDay,_this.assignee,_this.room,_this.place,const DeepCollectionEquality().hash(_this.additionalProperties));
}

@override
String toString() {
  final _this = this as NowEntry;
  return 'NowEntry(occurrenceId: ${_this.occurrenceId}, taskId: ${_this.taskId}, title: ${_this.title}, schedule: ${_this.schedule}, date: ${_this.date}, timeOfDay: ${_this.timeOfDay}, assignee: ${_this.assignee}, room: ${_this.room}, place: ${_this.place}, additionalProperties: ${_this.additionalProperties})';
}


}

/// @nodoc
abstract mixin class $NowEntryCopyWith<$Res>  {
  factory $NowEntryCopyWith(NowEntry value, $Res Function(NowEntry) _then) = _$NowEntryCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: "occurrence_id", required: true, disallowNullValue: true) String occurrenceId,@JsonKey(name: "task_id", required: true, disallowNullValue: true) String taskId,@JsonKey(required: true, disallowNullValue: true) String title,@JsonKey(required: true, disallowNullValue: true) TaskSchedule schedule,@JsonKey(disallowNullValue: true, includeIfNull: false) String? date,@JsonKey(name: "time_of_day", explicitJsonNullWhenNonNullField: true, fromJson: NowEntry._read_timeOfDay, toJson: NowEntry._write_timeOfDay) TimeOfDay? timeOfDay,@JsonKey(disallowNullValue: true, includeIfNull: false) HouseholdMember? assignee,@JsonKey(disallowNullValue: true, includeIfNull: false) Room? room,@JsonKey(disallowNullValue: true, includeIfNull: false) TaskPlace? place,@JsonKey(readValue: NowEntry._extras, fromJson: NowEntry._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$TimeOfDayCopyWith<$Res>? get timeOfDay;$HouseholdMemberCopyWith<$Res>? get assignee;$RoomCopyWith<$Res>? get room;$TaskPlaceCopyWith<$Res>? get place;

}
/// @nodoc
class _$NowEntryCopyWithImpl<$Res>
    implements $NowEntryCopyWith<$Res> {
  _$NowEntryCopyWithImpl(this._self, this._then);

  final NowEntry _self;
  final $Res Function(NowEntry) _then;

/// Create a copy of NowEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? occurrenceId = null,Object? taskId = null,Object? title = null,Object? schedule = null,Object? date = freezed,Object? timeOfDay = freezed,Object? assignee = freezed,Object? room = freezed,Object? place = freezed,Object? additionalProperties = null,}) {
  return _then(NowEntry(
occurrenceId: null == occurrenceId ? _self.occurrenceId : occurrenceId // ignore: cast_nullable_to_non_nullable
as String,taskId: null == taskId ? _self.taskId : taskId // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,schedule: null == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as TaskSchedule,date: freezed == date ? _self.date : date // ignore: cast_nullable_to_non_nullable
as String?,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as TimeOfDay?,assignee: freezed == assignee ? _self.assignee : assignee // ignore: cast_nullable_to_non_nullable
as HouseholdMember?,room: freezed == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as Room?,place: freezed == place ? _self.place : place // ignore: cast_nullable_to_non_nullable
as TaskPlace?,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of NowEntry
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TimeOfDayCopyWith<$Res>? get timeOfDay {
    if (_self.timeOfDay == null) {
    return null;
  }

  return $TimeOfDayCopyWith<$Res>(_self.timeOfDay!, (value) {
    return _then(_self.copyWith(timeOfDay: value));
  });
}/// Create a copy of NowEntry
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
}/// Create a copy of NowEntry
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
}/// Create a copy of NowEntry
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


/// Adds pattern-matching-related methods to [NowEntry].
extension NowEntryPatterns on NowEntry {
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
