// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'task_draft.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Draft {

 String get title; String get notes; Kind get kind; DateMode get mode;/// One-off: "2026-12-12". Kept while "No date" is chosen.
 String get date; bool get hasTime;/// "20:30", or empty.
 String get timeOfDay;/// Repeats after completion: the N of "every N".
 String get every; IntervalUnit get unit; String get firstDue; AfterStart get afterStart; String get lastDone;/// "Ends on a date", for both kinds that repeat.
 bool get hasEnd;/// Kept while the switch is off.
 String get endDate;/// Repeats on the calendar.
 Pattern get pattern;/// The N of every pattern: weeks for the weekdays, months for the last two.
 String get calEvery; IntervalUnit get calUnit; Set<Weekday> get chosenDays; String get day; NthWeekdayRuleOrdinal get ordinal; Weekday get weekday;/// The date that the rule is counted from. It may be in the past.
 String get calFrom;/// The schedule of a task that this build does not know. It is not shown, and goes back to the server as it came.
 Schedule? get kept;/// Used only while it is shown: see [hasDay].
 MissPolicy get missPolicy;/// The member has chosen it. Until then it follows the kind.
 bool get policyTouched;/// A member's id, or empty for nobody.
 String get assigneeId;/// The ids of the places that the task is at (never Home), in the order that the member chose.
 List<String> get placeIds;/// The steps, in the order that the member chose.
 List<DraftStep> get steps;/// The ids of the items that the task needs. Their order says nothing.
 List<String> get itemIds;
/// Create a copy of Draft
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DraftCopyWith<Draft> get copyWith => _$DraftCopyWithImpl<Draft>(this as Draft, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Draft;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Draft&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.notes, _this.notes) || other.notes == _this.notes)&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.mode, _this.mode) || other.mode == _this.mode)&&(identical(other.date, _this.date) || other.date == _this.date)&&(identical(other.hasTime, _this.hasTime) || other.hasTime == _this.hasTime)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&(identical(other.every, _this.every) || other.every == _this.every)&&(identical(other.unit, _this.unit) || other.unit == _this.unit)&&(identical(other.firstDue, _this.firstDue) || other.firstDue == _this.firstDue)&&(identical(other.afterStart, _this.afterStart) || other.afterStart == _this.afterStart)&&(identical(other.lastDone, _this.lastDone) || other.lastDone == _this.lastDone)&&(identical(other.hasEnd, _this.hasEnd) || other.hasEnd == _this.hasEnd)&&(identical(other.endDate, _this.endDate) || other.endDate == _this.endDate)&&(identical(other.pattern, _this.pattern) || other.pattern == _this.pattern)&&(identical(other.calEvery, _this.calEvery) || other.calEvery == _this.calEvery)&&(identical(other.calUnit, _this.calUnit) || other.calUnit == _this.calUnit)&&const DeepCollectionEquality().equals(other.chosenDays, _this.chosenDays)&&(identical(other.day, _this.day) || other.day == _this.day)&&(identical(other.ordinal, _this.ordinal) || other.ordinal == _this.ordinal)&&(identical(other.weekday, _this.weekday) || other.weekday == _this.weekday)&&(identical(other.calFrom, _this.calFrom) || other.calFrom == _this.calFrom)&&(identical(other.kept, _this.kept) || other.kept == _this.kept)&&(identical(other.missPolicy, _this.missPolicy) || other.missPolicy == _this.missPolicy)&&(identical(other.policyTouched, _this.policyTouched) || other.policyTouched == _this.policyTouched)&&(identical(other.assigneeId, _this.assigneeId) || other.assigneeId == _this.assigneeId)&&const DeepCollectionEquality().equals(other.placeIds, _this.placeIds)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&const DeepCollectionEquality().equals(other.itemIds, _this.itemIds));
}


@override
int get hashCode {
  final _this = this as Draft;
  return Object.hashAll([runtimeType,_this.title,_this.notes,_this.kind,_this.mode,_this.date,_this.hasTime,_this.timeOfDay,_this.every,_this.unit,_this.firstDue,_this.afterStart,_this.lastDone,_this.hasEnd,_this.endDate,_this.pattern,_this.calEvery,_this.calUnit,const DeepCollectionEquality().hash(_this.chosenDays),_this.day,_this.ordinal,_this.weekday,_this.calFrom,_this.kept,_this.missPolicy,_this.policyTouched,_this.assigneeId,const DeepCollectionEquality().hash(_this.placeIds),const DeepCollectionEquality().hash(_this.steps),const DeepCollectionEquality().hash(_this.itemIds)]);
}



}

/// @nodoc
abstract mixin class $DraftCopyWith<$Res>  {
  factory $DraftCopyWith(Draft value, $Res Function(Draft) _then) = _$DraftCopyWithImpl;
@useResult
$Res call({
 String title, String notes, Kind kind, DateMode mode, String date, bool hasTime, String timeOfDay, String every, IntervalUnit unit, String firstDue, AfterStart afterStart, String lastDone, bool hasEnd, String endDate, Pattern pattern, String calEvery, IntervalUnit calUnit, Set<Weekday> chosenDays, String day, NthWeekdayRuleOrdinal ordinal, Weekday weekday, String calFrom, Schedule? kept, MissPolicy missPolicy, bool policyTouched, String assigneeId, List<String> placeIds, List<DraftStep> steps, List<String> itemIds
});




}
/// @nodoc
class _$DraftCopyWithImpl<$Res>
    implements $DraftCopyWith<$Res> {
  _$DraftCopyWithImpl(this._self, this._then);

  final Draft _self;
  final $Res Function(Draft) _then;

/// Create a copy of Draft
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? title = null,Object? notes = null,Object? kind = null,Object? mode = null,Object? date = null,Object? hasTime = null,Object? timeOfDay = null,Object? every = null,Object? unit = null,Object? firstDue = null,Object? afterStart = null,Object? lastDone = null,Object? hasEnd = null,Object? endDate = null,Object? pattern = null,Object? calEvery = null,Object? calUnit = null,Object? chosenDays = null,Object? day = null,Object? ordinal = null,Object? weekday = null,Object? calFrom = null,Object? kept = freezed,Object? missPolicy = null,Object? policyTouched = null,Object? assigneeId = null,Object? placeIds = null,Object? steps = null,Object? itemIds = null,}) {
  return _then(Draft(
title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,notes: null == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as String,kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as Kind,mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as DateMode,date: null == date ? _self.date : date // ignore: cast_nullable_to_non_nullable
as String,hasTime: null == hasTime ? _self.hasTime : hasTime // ignore: cast_nullable_to_non_nullable
as bool,timeOfDay: null == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as String,every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as String,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as IntervalUnit,firstDue: null == firstDue ? _self.firstDue : firstDue // ignore: cast_nullable_to_non_nullable
as String,afterStart: null == afterStart ? _self.afterStart : afterStart // ignore: cast_nullable_to_non_nullable
as AfterStart,lastDone: null == lastDone ? _self.lastDone : lastDone // ignore: cast_nullable_to_non_nullable
as String,hasEnd: null == hasEnd ? _self.hasEnd : hasEnd // ignore: cast_nullable_to_non_nullable
as bool,endDate: null == endDate ? _self.endDate : endDate // ignore: cast_nullable_to_non_nullable
as String,pattern: null == pattern ? _self.pattern : pattern // ignore: cast_nullable_to_non_nullable
as Pattern,calEvery: null == calEvery ? _self.calEvery : calEvery // ignore: cast_nullable_to_non_nullable
as String,calUnit: null == calUnit ? _self.calUnit : calUnit // ignore: cast_nullable_to_non_nullable
as IntervalUnit,chosenDays: null == chosenDays ? _self.chosenDays : chosenDays // ignore: cast_nullable_to_non_nullable
as Set<Weekday>,day: null == day ? _self.day : day // ignore: cast_nullable_to_non_nullable
as String,ordinal: null == ordinal ? _self.ordinal : ordinal // ignore: cast_nullable_to_non_nullable
as NthWeekdayRuleOrdinal,weekday: null == weekday ? _self.weekday : weekday // ignore: cast_nullable_to_non_nullable
as Weekday,calFrom: null == calFrom ? _self.calFrom : calFrom // ignore: cast_nullable_to_non_nullable
as String,kept: freezed == kept ? _self.kept : kept // ignore: cast_nullable_to_non_nullable
as Schedule?,missPolicy: null == missPolicy ? _self.missPolicy : missPolicy // ignore: cast_nullable_to_non_nullable
as MissPolicy,policyTouched: null == policyTouched ? _self.policyTouched : policyTouched // ignore: cast_nullable_to_non_nullable
as bool,assigneeId: null == assigneeId ? _self.assigneeId : assigneeId // ignore: cast_nullable_to_non_nullable
as String,placeIds: null == placeIds ? _self.placeIds : placeIds // ignore: cast_nullable_to_non_nullable
as List<String>,steps: null == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<DraftStep>,itemIds: null == itemIds ? _self.itemIds : itemIds // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [Draft].
extension DraftPatterns on Draft {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Draft value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Draft() when $default != null:
return $default(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Draft value)  $default,){
final _that = this;
switch (_that) {
case _Draft():
return $default(_that);case _:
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Draft value)?  $default,){
final _that = this;
switch (_that) {
case _Draft() when $default != null:
return $default(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String title,  String notes,  Kind kind,  DateMode mode,  String date,  bool hasTime,  String timeOfDay,  String every,  IntervalUnit unit,  String firstDue,  AfterStart afterStart,  String lastDone,  bool hasEnd,  String endDate,  Pattern pattern,  String calEvery,  IntervalUnit calUnit,  Set<Weekday> chosenDays,  String day,  NthWeekdayRuleOrdinal ordinal,  Weekday weekday,  String calFrom,  Schedule? kept,  MissPolicy missPolicy,  bool policyTouched,  String assigneeId,  List<String> placeIds,  List<DraftStep> steps,  List<String> itemIds)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Draft() when $default != null:
return $default(_that.title,_that.notes,_that.kind,_that.mode,_that.date,_that.hasTime,_that.timeOfDay,_that.every,_that.unit,_that.firstDue,_that.afterStart,_that.lastDone,_that.hasEnd,_that.endDate,_that.pattern,_that.calEvery,_that.calUnit,_that.chosenDays,_that.day,_that.ordinal,_that.weekday,_that.calFrom,_that.kept,_that.missPolicy,_that.policyTouched,_that.assigneeId,_that.placeIds,_that.steps,_that.itemIds);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String title,  String notes,  Kind kind,  DateMode mode,  String date,  bool hasTime,  String timeOfDay,  String every,  IntervalUnit unit,  String firstDue,  AfterStart afterStart,  String lastDone,  bool hasEnd,  String endDate,  Pattern pattern,  String calEvery,  IntervalUnit calUnit,  Set<Weekday> chosenDays,  String day,  NthWeekdayRuleOrdinal ordinal,  Weekday weekday,  String calFrom,  Schedule? kept,  MissPolicy missPolicy,  bool policyTouched,  String assigneeId,  List<String> placeIds,  List<DraftStep> steps,  List<String> itemIds)  $default,) {final _that = this;
switch (_that) {
case _Draft():
return $default(_that.title,_that.notes,_that.kind,_that.mode,_that.date,_that.hasTime,_that.timeOfDay,_that.every,_that.unit,_that.firstDue,_that.afterStart,_that.lastDone,_that.hasEnd,_that.endDate,_that.pattern,_that.calEvery,_that.calUnit,_that.chosenDays,_that.day,_that.ordinal,_that.weekday,_that.calFrom,_that.kept,_that.missPolicy,_that.policyTouched,_that.assigneeId,_that.placeIds,_that.steps,_that.itemIds);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String title,  String notes,  Kind kind,  DateMode mode,  String date,  bool hasTime,  String timeOfDay,  String every,  IntervalUnit unit,  String firstDue,  AfterStart afterStart,  String lastDone,  bool hasEnd,  String endDate,  Pattern pattern,  String calEvery,  IntervalUnit calUnit,  Set<Weekday> chosenDays,  String day,  NthWeekdayRuleOrdinal ordinal,  Weekday weekday,  String calFrom,  Schedule? kept,  MissPolicy missPolicy,  bool policyTouched,  String assigneeId,  List<String> placeIds,  List<DraftStep> steps,  List<String> itemIds)?  $default,) {final _that = this;
switch (_that) {
case _Draft() when $default != null:
return $default(_that.title,_that.notes,_that.kind,_that.mode,_that.date,_that.hasTime,_that.timeOfDay,_that.every,_that.unit,_that.firstDue,_that.afterStart,_that.lastDone,_that.hasEnd,_that.endDate,_that.pattern,_that.calEvery,_that.calUnit,_that.chosenDays,_that.day,_that.ordinal,_that.weekday,_that.calFrom,_that.kept,_that.missPolicy,_that.policyTouched,_that.assigneeId,_that.placeIds,_that.steps,_that.itemIds);case _:
  return null;

}
}

}

/// @nodoc


class _Draft extends Draft {
  const _Draft({this.title = '', this.notes = '', this.kind = Kind.oneOff, this.mode = DateMode.scheduledDay, required this.date, this.hasTime = false, this.timeOfDay = '', this.every = '1', this.unit = IntervalUnit.months, required this.firstDue, this.afterStart = AfterStart.firstDue, this.lastDone = '', this.hasEnd = false, this.endDate = '', this.pattern = Pattern.interval, this.calEvery = '1', this.calUnit = IntervalUnit.weeks,  Set<Weekday> chosenDays = const <Weekday>{}, this.day = '1', this.ordinal = NthWeekdayRuleOrdinal.first, this.weekday = Weekday.monday, required this.calFrom, this.kept, this.missPolicy = MissPolicy.staysUntilHandled, this.policyTouched = false, this.assigneeId = '',  List<String> placeIds = const <String>[],  List<DraftStep> steps = const <DraftStep>[],  List<String> itemIds = const <String>[]}): _chosenDays = chosenDays,_placeIds = placeIds,_steps = steps,_itemIds = itemIds,super._();
  

@override@JsonKey() final  String title;
@override@JsonKey() final  String notes;
@override@JsonKey() final  Kind kind;
@override@JsonKey() final  DateMode mode;
/// One-off: "2026-12-12". Kept while "No date" is chosen.
@override final  String date;
@override@JsonKey() final  bool hasTime;
/// "20:30", or empty.
@override@JsonKey() final  String timeOfDay;
/// Repeats after completion: the N of "every N".
@override@JsonKey() final  String every;
@override@JsonKey() final  IntervalUnit unit;
@override final  String firstDue;
@override@JsonKey() final  AfterStart afterStart;
@override@JsonKey() final  String lastDone;
/// "Ends on a date", for both kinds that repeat.
@override@JsonKey() final  bool hasEnd;
/// Kept while the switch is off.
@override@JsonKey() final  String endDate;
/// Repeats on the calendar.
@override@JsonKey() final  Pattern pattern;
/// The N of every pattern: weeks for the weekdays, months for the last two.
@override@JsonKey() final  String calEvery;
@override@JsonKey() final  IntervalUnit calUnit;
 final  Set<Weekday> _chosenDays;
@override@JsonKey() Set<Weekday> get chosenDays {
  if (_chosenDays is EqualUnmodifiableSetView) return _chosenDays;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_chosenDays);
}

@override@JsonKey() final  String day;
@override@JsonKey() final  NthWeekdayRuleOrdinal ordinal;
@override@JsonKey() final  Weekday weekday;
/// The date that the rule is counted from. It may be in the past.
@override final  String calFrom;
/// The schedule of a task that this build does not know. It is not shown, and goes back to the server as it came.
@override final  Schedule? kept;
/// Used only while it is shown: see [hasDay].
@override@JsonKey() final  MissPolicy missPolicy;
/// The member has chosen it. Until then it follows the kind.
@override@JsonKey() final  bool policyTouched;
/// A member's id, or empty for nobody.
@override@JsonKey() final  String assigneeId;
/// The ids of the places that the task is at (never Home), in the order that the member chose.
 final  List<String> _placeIds;
/// The ids of the places that the task is at (never Home), in the order that the member chose.
@override@JsonKey() List<String> get placeIds {
  if (_placeIds is EqualUnmodifiableListView) return _placeIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_placeIds);
}

/// The steps, in the order that the member chose.
 final  List<DraftStep> _steps;
/// The steps, in the order that the member chose.
@override@JsonKey() List<DraftStep> get steps {
  if (_steps is EqualUnmodifiableListView) return _steps;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_steps);
}

/// The ids of the items that the task needs. Their order says nothing.
 final  List<String> _itemIds;
/// The ids of the items that the task needs. Their order says nothing.
@override@JsonKey() List<String> get itemIds {
  if (_itemIds is EqualUnmodifiableListView) return _itemIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_itemIds);
}


/// Create a copy of Draft
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DraftCopyWith<_Draft> get copyWith => __$DraftCopyWithImpl<_Draft>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Draft&&(identical(other.title, title) || other.title == title)&&(identical(other.notes, notes) || other.notes == notes)&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.mode, mode) || other.mode == mode)&&(identical(other.date, date) || other.date == date)&&(identical(other.hasTime, hasTime) || other.hasTime == hasTime)&&(identical(other.timeOfDay, timeOfDay) || other.timeOfDay == timeOfDay)&&(identical(other.every, every) || other.every == every)&&(identical(other.unit, unit) || other.unit == unit)&&(identical(other.firstDue, firstDue) || other.firstDue == firstDue)&&(identical(other.afterStart, afterStart) || other.afterStart == afterStart)&&(identical(other.lastDone, lastDone) || other.lastDone == lastDone)&&(identical(other.hasEnd, hasEnd) || other.hasEnd == hasEnd)&&(identical(other.endDate, endDate) || other.endDate == endDate)&&(identical(other.pattern, pattern) || other.pattern == pattern)&&(identical(other.calEvery, calEvery) || other.calEvery == calEvery)&&(identical(other.calUnit, calUnit) || other.calUnit == calUnit)&&const DeepCollectionEquality().equals(other.chosenDays, _chosenDays)&&(identical(other.day, day) || other.day == day)&&(identical(other.ordinal, ordinal) || other.ordinal == ordinal)&&(identical(other.weekday, weekday) || other.weekday == weekday)&&(identical(other.calFrom, calFrom) || other.calFrom == calFrom)&&(identical(other.kept, kept) || other.kept == kept)&&(identical(other.missPolicy, missPolicy) || other.missPolicy == missPolicy)&&(identical(other.policyTouched, policyTouched) || other.policyTouched == policyTouched)&&(identical(other.assigneeId, assigneeId) || other.assigneeId == assigneeId)&&const DeepCollectionEquality().equals(other.placeIds, _placeIds)&&const DeepCollectionEquality().equals(other.steps, _steps)&&const DeepCollectionEquality().equals(other.itemIds, _itemIds));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,title,notes,kind,mode,date,hasTime,timeOfDay,every,unit,firstDue,afterStart,lastDone,hasEnd,endDate,pattern,calEvery,calUnit,const DeepCollectionEquality().hash(_chosenDays),day,ordinal,weekday,calFrom,kept,missPolicy,policyTouched,assigneeId,const DeepCollectionEquality().hash(_placeIds),const DeepCollectionEquality().hash(_steps),const DeepCollectionEquality().hash(_itemIds)]);
}



}

/// @nodoc
abstract mixin class _$DraftCopyWith<$Res> implements $DraftCopyWith<$Res> {
  factory _$DraftCopyWith(_Draft value, $Res Function(_Draft) _then) = __$DraftCopyWithImpl;
@override @useResult
$Res call({
 String title, String notes, Kind kind, DateMode mode, String date, bool hasTime, String timeOfDay, String every, IntervalUnit unit, String firstDue, AfterStart afterStart, String lastDone, bool hasEnd, String endDate, Pattern pattern, String calEvery, IntervalUnit calUnit, Set<Weekday> chosenDays, String day, NthWeekdayRuleOrdinal ordinal, Weekday weekday, String calFrom, Schedule? kept, MissPolicy missPolicy, bool policyTouched, String assigneeId, List<String> placeIds, List<DraftStep> steps, List<String> itemIds
});




}
/// @nodoc
class __$DraftCopyWithImpl<$Res>
    implements _$DraftCopyWith<$Res> {
  __$DraftCopyWithImpl(this._self, this._then);

  final _Draft _self;
  final $Res Function(_Draft) _then;

/// Create a copy of Draft
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? title = null,Object? notes = null,Object? kind = null,Object? mode = null,Object? date = null,Object? hasTime = null,Object? timeOfDay = null,Object? every = null,Object? unit = null,Object? firstDue = null,Object? afterStart = null,Object? lastDone = null,Object? hasEnd = null,Object? endDate = null,Object? pattern = null,Object? calEvery = null,Object? calUnit = null,Object? chosenDays = null,Object? day = null,Object? ordinal = null,Object? weekday = null,Object? calFrom = null,Object? kept = freezed,Object? missPolicy = null,Object? policyTouched = null,Object? assigneeId = null,Object? placeIds = null,Object? steps = null,Object? itemIds = null,}) {
  return _then(_Draft(
title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,notes: null == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as String,kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as Kind,mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as DateMode,date: null == date ? _self.date : date // ignore: cast_nullable_to_non_nullable
as String,hasTime: null == hasTime ? _self.hasTime : hasTime // ignore: cast_nullable_to_non_nullable
as bool,timeOfDay: null == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as String,every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as String,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as IntervalUnit,firstDue: null == firstDue ? _self.firstDue : firstDue // ignore: cast_nullable_to_non_nullable
as String,afterStart: null == afterStart ? _self.afterStart : afterStart // ignore: cast_nullable_to_non_nullable
as AfterStart,lastDone: null == lastDone ? _self.lastDone : lastDone // ignore: cast_nullable_to_non_nullable
as String,hasEnd: null == hasEnd ? _self.hasEnd : hasEnd // ignore: cast_nullable_to_non_nullable
as bool,endDate: null == endDate ? _self.endDate : endDate // ignore: cast_nullable_to_non_nullable
as String,pattern: null == pattern ? _self.pattern : pattern // ignore: cast_nullable_to_non_nullable
as Pattern,calEvery: null == calEvery ? _self.calEvery : calEvery // ignore: cast_nullable_to_non_nullable
as String,calUnit: null == calUnit ? _self.calUnit : calUnit // ignore: cast_nullable_to_non_nullable
as IntervalUnit,chosenDays: null == chosenDays ? _self._chosenDays : chosenDays // ignore: cast_nullable_to_non_nullable
as Set<Weekday>,day: null == day ? _self.day : day // ignore: cast_nullable_to_non_nullable
as String,ordinal: null == ordinal ? _self.ordinal : ordinal // ignore: cast_nullable_to_non_nullable
as NthWeekdayRuleOrdinal,weekday: null == weekday ? _self.weekday : weekday // ignore: cast_nullable_to_non_nullable
as Weekday,calFrom: null == calFrom ? _self.calFrom : calFrom // ignore: cast_nullable_to_non_nullable
as String,kept: freezed == kept ? _self.kept : kept // ignore: cast_nullable_to_non_nullable
as Schedule?,missPolicy: null == missPolicy ? _self.missPolicy : missPolicy // ignore: cast_nullable_to_non_nullable
as MissPolicy,policyTouched: null == policyTouched ? _self.policyTouched : policyTouched // ignore: cast_nullable_to_non_nullable
as bool,assigneeId: null == assigneeId ? _self.assigneeId : assigneeId // ignore: cast_nullable_to_non_nullable
as String,placeIds: null == placeIds ? _self._placeIds : placeIds // ignore: cast_nullable_to_non_nullable
as List<String>,steps: null == steps ? _self._steps : steps // ignore: cast_nullable_to_non_nullable
as List<DraftStep>,itemIds: null == itemIds ? _self._itemIds : itemIds // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}


}

// dart format on
