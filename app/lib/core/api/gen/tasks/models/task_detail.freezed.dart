// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'task_detail.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TaskDetail {


/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaskDetailCopyWith<TaskDetail> get copyWith => _$TaskDetailCopyWithImpl<TaskDetail>(this as TaskDetail, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TaskDetail;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TaskDetail&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.notes, _this.notes) || other.notes == _this.notes)&&(identical(other.schedule, _this.schedule) || other.schedule == _this.schedule)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&(identical(other.missPolicy, _this.missPolicy) || other.missPolicy == _this.missPolicy)&&(identical(other.paused, _this.paused) || other.paused == _this.paused)&&(identical(other.openOccurrenceId, _this.openOccurrenceId) || other.openOccurrenceId == _this.openOccurrenceId)&&(identical(other.assigneeId, _this.assigneeId) || other.assigneeId == _this.assigneeId)&&const DeepCollectionEquality().equals(other.places, _this.places)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&const DeepCollectionEquality().equals(other.items, _this.items)&&const DeepCollectionEquality().equals(other.doneBefore, _this.doneBefore)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as TaskDetail;
  return Object.hash(runtimeType,_this.id,_this.title,_this.notes,_this.schedule,_this.timeOfDay,_this.missPolicy,_this.paused,_this.openOccurrenceId,_this.assigneeId,const DeepCollectionEquality().hash(_this.places),const DeepCollectionEquality().hash(_this.steps),const DeepCollectionEquality().hash(_this.items),const DeepCollectionEquality().hash(_this.doneBefore),const DeepCollectionEquality().hash(_this.additionalProperties));
}



}

/// @nodoc
abstract mixin class $TaskDetailCopyWith<$Res>  {
  factory $TaskDetailCopyWith(TaskDetail value, $Res Function(TaskDetail) _then) = _$TaskDetailCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String id,@JsonKey(required: true, disallowNullValue: true) String title,@JsonKey(disallowNullValue: true, includeIfNull: false) String? notes,@JsonKey(required: true, disallowNullValue: true) TaskSchedule schedule,@JsonKey(name: "time_of_day", explicitJsonNullWhenNonNullField: true, fromJson: TaskDetail._read_timeOfDay, toJson: TaskDetail._write_timeOfDay) TimeOfDay? timeOfDay,@JsonKey(name: "miss_policy", required: true, disallowNullValue: true, fromJson: TaskDetail._read_missPolicy, toJson: TaskDetail._write_missPolicy) MissPolicy missPolicy,@JsonKey(required: true, disallowNullValue: true) bool paused,@JsonKey(name: "open_occurrence_id", disallowNullValue: true, includeIfNull: false) String? openOccurrenceId,@JsonKey(name: "assignee_id", disallowNullValue: true, includeIfNull: false) String? assigneeId,@JsonKey(required: true, disallowNullValue: true) List<TaskPlace> places,@JsonKey(required: true, disallowNullValue: true) List<TaskStep> steps,@JsonKey(required: true, disallowNullValue: true) List<LocatedItem> items,@JsonKey(name: "done_before", required: true, disallowNullValue: true) List<TaskCompletion> doneBefore,@JsonKey(readValue: TaskDetail._extras, fromJson: TaskDetail._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$TimeOfDayCopyWith<$Res>? get timeOfDay;

}
/// @nodoc
class _$TaskDetailCopyWithImpl<$Res>
    implements $TaskDetailCopyWith<$Res> {
  _$TaskDetailCopyWithImpl(this._self, this._then);

  final TaskDetail _self;
  final $Res Function(TaskDetail) _then;

/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? notes = freezed,Object? schedule = null,Object? timeOfDay = freezed,Object? missPolicy = null,Object? paused = null,Object? openOccurrenceId = freezed,Object? assigneeId = freezed,Object? places = null,Object? steps = null,Object? items = null,Object? doneBefore = null,Object? additionalProperties = null,}) {
  return _then(TaskDetail(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,notes: freezed == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as String?,schedule: null == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as TaskSchedule,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as TimeOfDay?,missPolicy: null == missPolicy ? _self.missPolicy : missPolicy // ignore: cast_nullable_to_non_nullable
as MissPolicy,paused: null == paused ? _self.paused : paused // ignore: cast_nullable_to_non_nullable
as bool,openOccurrenceId: freezed == openOccurrenceId ? _self.openOccurrenceId : openOccurrenceId // ignore: cast_nullable_to_non_nullable
as String?,assigneeId: freezed == assigneeId ? _self.assigneeId : assigneeId // ignore: cast_nullable_to_non_nullable
as String?,places: null == places ? _self.places : places // ignore: cast_nullable_to_non_nullable
as List<TaskPlace>,steps: null == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<TaskStep>,items: null == items ? _self.items : items // ignore: cast_nullable_to_non_nullable
as List<LocatedItem>,doneBefore: null == doneBefore ? _self.doneBefore : doneBefore // ignore: cast_nullable_to_non_nullable
as List<TaskCompletion>,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of TaskDetail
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
}
}


/// Adds pattern-matching-related methods to [TaskDetail].
extension TaskDetailPatterns on TaskDetail {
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
