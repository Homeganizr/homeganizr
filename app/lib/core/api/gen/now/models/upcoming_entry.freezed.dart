// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'upcoming_entry.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$UpcomingEntry {


/// Create a copy of UpcomingEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UpcomingEntryCopyWith<UpcomingEntry> get copyWith => _$UpcomingEntryCopyWithImpl<UpcomingEntry>(this as UpcomingEntry, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UpcomingEntry;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UpcomingEntry&&(identical(other.taskId, _this.taskId) || other.taskId == _this.taskId)&&(identical(other.occurrenceId, _this.occurrenceId) || other.occurrenceId == _this.occurrenceId)&&(identical(other.actionable, _this.actionable) || other.actionable == _this.actionable)&&(identical(other.deadline, _this.deadline) || other.deadline == _this.deadline)&&const DeepCollectionEquality().equals(other.additionalProperties, _this.additionalProperties));
}


@override
int get hashCode {
  final _this = this as UpcomingEntry;
  return Object.hash(runtimeType,_this.taskId,_this.occurrenceId,_this.actionable,_this.deadline,const DeepCollectionEquality().hash(_this.additionalProperties));
}

@override
String toString() {
  final _this = this as UpcomingEntry;
  return 'UpcomingEntry(taskId: ${_this.taskId}, occurrenceId: ${_this.occurrenceId}, actionable: ${_this.actionable}, deadline: ${_this.deadline}, additionalProperties: ${_this.additionalProperties})';
}


}

/// @nodoc
abstract mixin class $UpcomingEntryCopyWith<$Res>  {
  factory $UpcomingEntryCopyWith(UpcomingEntry value, $Res Function(UpcomingEntry) _then) = _$UpcomingEntryCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: "task_id", required: true, disallowNullValue: true) String taskId,@JsonKey(name: "occurrence_id", disallowNullValue: true, includeIfNull: false) String? occurrenceId,@JsonKey(required: true, disallowNullValue: true) bool actionable,@JsonKey(required: true, disallowNullValue: true) bool deadline,@JsonKey(readValue: UpcomingEntry._extras, fromJson: UpcomingEntry._readExtras, includeToJson: false) Map<String, Object?> additionalProperties
});




}
/// @nodoc
class _$UpcomingEntryCopyWithImpl<$Res>
    implements $UpcomingEntryCopyWith<$Res> {
  _$UpcomingEntryCopyWithImpl(this._self, this._then);

  final UpcomingEntry _self;
  final $Res Function(UpcomingEntry) _then;

/// Create a copy of UpcomingEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? taskId = null,Object? occurrenceId = freezed,Object? actionable = null,Object? deadline = null,Object? additionalProperties = null,}) {
  return _then(UpcomingEntry(
taskId: null == taskId ? _self.taskId : taskId // ignore: cast_nullable_to_non_nullable
as String,occurrenceId: freezed == occurrenceId ? _self.occurrenceId : occurrenceId // ignore: cast_nullable_to_non_nullable
as String?,actionable: null == actionable ? _self.actionable : actionable // ignore: cast_nullable_to_non_nullable
as bool,deadline: null == deadline ? _self.deadline : deadline // ignore: cast_nullable_to_non_nullable
as bool,additionalProperties: null == additionalProperties ? _self.additionalProperties : additionalProperties // ignore: cast_nullable_to_non_nullable
as Map<String, Object?>,
  ));
}

}


/// Adds pattern-matching-related methods to [UpcomingEntry].
extension UpcomingEntryPatterns on UpcomingEntry {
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
