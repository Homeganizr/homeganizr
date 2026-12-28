// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'running_task.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$RunningTask {


/// Create a copy of RunningTask
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RunningTaskCopyWith<RunningTask> get copyWith => _$RunningTaskCopyWithImpl<RunningTask>(this as RunningTask, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as RunningTask;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RunningTask&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.schedule, _this.schedule) || other.schedule == _this.schedule)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&(identical(other.assignee, _this.assignee) || other.assignee == _this.assignee)&&const DeepCollectionEquality().equals(other.places, _this.places)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&(identical(other.next, _this.next) || other.next == _this.next)&&(identical(other.nextDate, _this.nextDate) || other.nextDate == _this.nextDate)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as RunningTask;
  return Object.hash(runtimeType,_this.id,_this.title,_this.schedule,_this.timeOfDay,_this.assignee,const DeepCollectionEquality().hash(_this.places),const DeepCollectionEquality().hash(_this.steps),_this.next,_this.nextDate,const DeepCollectionEquality().hash(_this.additionalProperties));
}



}

/// @nodoc
abstract mixin class $RunningTaskCopyWith<$Res>  {
  factory $RunningTaskCopyWith(RunningTask value, $Res Function(RunningTask) _then) = _$RunningTaskCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, disallowNullValue: true) String id,@JsonKey(required: true, disallowNullValue: true) String title,@JsonKey(required: true, disallowNullValue: true) TaskSchedule schedule,@JsonKey(name: "time_of_day", explicitJsonNullWhenNonNullField: true, fromJson: RunningTask._read_timeOfDay, toJson: RunningTask._write_timeOfDay) TimeOfDay? timeOfDay,@JsonKey(disallowNullValue: true, includeIfNull: false) HouseholdMember? assignee,@JsonKey(required: true, disallowNullValue: true) List<TaskPlace> places,@JsonKey(required: true, disallowNullValue: true) List<TaskStep> steps,@JsonKey(required: true, disallowNullValue: true, fromJson: RunningTask._read_next, toJson: RunningTask._write_next) TaskNext next,@JsonKey(name: "next_date", disallowNullValue: true, includeIfNull: false) String? nextDate,@JsonKey(readValue: RunningTask._extras, fromJson: RunningTask._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});


$TimeOfDayCopyWith<$Res>? get timeOfDay;$HouseholdMemberCopyWith<$Res>? get assignee;

}
/// @nodoc
class _$RunningTaskCopyWithImpl<$Res>
    implements $RunningTaskCopyWith<$Res> {
  _$RunningTaskCopyWithImpl(this._self, this._then);

  final RunningTask _self;
  final $Res Function(RunningTask) _then;

/// Create a copy of RunningTask
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? schedule = null,Object? timeOfDay = freezed,Object? assignee = freezed,Object? places = null,Object? steps = null,Object? next = null,Object? nextDate = freezed,Object? additionalProperties = null,}) {
  return _then(RunningTask(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,schedule: null == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as TaskSchedule,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as TimeOfDay?,assignee: freezed == assignee ? _self.assignee : assignee // ignore: cast_nullable_to_non_nullable
as HouseholdMember?,places: null == places ? _self.places : places // ignore: cast_nullable_to_non_nullable
as List<TaskPlace>,steps: null == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<TaskStep>,next: null == next ? _self.next : next // ignore: cast_nullable_to_non_nullable
as TaskNext,nextDate: freezed == nextDate ? _self.nextDate : nextDate // ignore: cast_nullable_to_non_nullable
as String?,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}
/// Create a copy of RunningTask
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
}/// Create a copy of RunningTask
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
}
}


/// Adds pattern-matching-related methods to [RunningTask].
extension RunningTaskPatterns on RunningTask {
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
