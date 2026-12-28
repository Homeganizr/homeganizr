// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'task_input.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TaskInput {


/// Create a copy of TaskInput
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaskInputCopyWith<TaskInput> get copyWith => _$TaskInputCopyWithImpl<TaskInput>(this as TaskInput, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TaskInput;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TaskInput&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.notes, _this.notes) || other.notes == _this.notes)&&(identical(other.schedule, _this.schedule) || other.schedule == _this.schedule)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&(identical(other.missPolicy, _this.missPolicy) || other.missPolicy == _this.missPolicy)&&(identical(other.assigneeId, _this.assigneeId) || other.assigneeId == _this.assigneeId)&&const DeepCollectionEquality().equals(other.placeIds, _this.placeIds)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&const DeepCollectionEquality().equals(other.itemIds, _this.itemIds));
}


@override
int get hashCode {
  final _this = this as TaskInput;
  return Object.hash(runtimeType,_this.title,_this.notes,_this.schedule,_this.timeOfDay,_this.missPolicy,_this.assigneeId,const DeepCollectionEquality().hash(_this.placeIds),const DeepCollectionEquality().hash(_this.steps),const DeepCollectionEquality().hash(_this.itemIds));
}



}

/// @nodoc
abstract mixin class $TaskInputCopyWith<$Res>  {
  factory $TaskInputCopyWith(TaskInput value, $Res Function(TaskInput) _then) = _$TaskInputCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: TaskInput._read_title, toJson: TaskInput._write_title) TaskTitle title,@JsonKey(explicitJsonNullWhenNonNullField: true, fromJson: TaskInput._read_notes, toJson: TaskInput._write_notes) TaskNotes? notes,@JsonKey(required: true, disallowNullValue: true) Schedule schedule,@JsonKey(name: "time_of_day", explicitJsonNullWhenNonNullField: true, fromJson: TaskInput._read_timeOfDay, toJson: TaskInput._write_timeOfDay) TimeOfDay? timeOfDay,@JsonKey(name: "miss_policy", disallowNullValue: true, includeIfNull: false, fromJson: TaskInput._read_missPolicy, toJson: TaskInput._write_missPolicy) MissPolicy? missPolicy,@JsonKey(name: "assignee_id", disallowNullValue: true, includeIfNull: false) String? assigneeId,@JsonKey(name: "place_ids", disallowNullValue: true, includeIfNull: false) List<String>? placeIds,@JsonKey(disallowNullValue: true, includeIfNull: false) List<TaskStepInput>? steps,@JsonKey(name: "item_ids", disallowNullValue: true, includeIfNull: false) List<String>? itemIds
});


$TaskTitleCopyWith<$Res> get title;$TaskNotesCopyWith<$Res>? get notes;$TimeOfDayCopyWith<$Res>? get timeOfDay;

}
/// @nodoc
class _$TaskInputCopyWithImpl<$Res>
    implements $TaskInputCopyWith<$Res> {
  _$TaskInputCopyWithImpl(this._self, this._then);

  final TaskInput _self;
  final $Res Function(TaskInput) _then;

/// Create a copy of TaskInput
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? title = null,Object? notes = freezed,Object? schedule = null,Object? timeOfDay = freezed,Object? missPolicy = freezed,Object? assigneeId = freezed,Object? placeIds = freezed,Object? steps = freezed,Object? itemIds = freezed,}) {
  return _then(TaskInput(
title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as TaskTitle,notes: freezed == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as TaskNotes?,schedule: null == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as Schedule,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as TimeOfDay?,missPolicy: freezed == missPolicy ? _self.missPolicy : missPolicy // ignore: cast_nullable_to_non_nullable
as MissPolicy?,assigneeId: freezed == assigneeId ? _self.assigneeId : assigneeId // ignore: cast_nullable_to_non_nullable
as String?,placeIds: freezed == placeIds ? _self.placeIds : placeIds // ignore: cast_nullable_to_non_nullable
as List<String>?,steps: freezed == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<TaskStepInput>?,itemIds: freezed == itemIds ? _self.itemIds : itemIds // ignore: cast_nullable_to_non_nullable
as List<String>?,
  ));
}
/// Create a copy of TaskInput
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TaskTitleCopyWith<$Res> get title {
  
  return $TaskTitleCopyWith<$Res>(_self.title, (value) {
    return _then(_self.copyWith(title: value));
  });
}/// Create a copy of TaskInput
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TaskNotesCopyWith<$Res>? get notes {
    if (_self.notes == null) {
    return null;
  }

  return $TaskNotesCopyWith<$Res>(_self.notes!, (value) {
    return _then(_self.copyWith(notes: value));
  });
}/// Create a copy of TaskInput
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


/// Adds pattern-matching-related methods to [TaskInput].
extension TaskInputPatterns on TaskInput {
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
