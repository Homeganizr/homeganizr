// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'calendar_rule.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CalendarRuleUnknown {





@override
bool operator ==(Object other) {
  final _this = this as CalendarRuleUnknown;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CalendarRuleUnknown&&const DeepCollectionEquality().equals(other.rawJson, _this.rawJson));
}


@override
int get hashCode {
  final _this = this as CalendarRuleUnknown;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.rawJson));
}

@override
String toString() {
  final _this = this as CalendarRuleUnknown;
  return 'CalendarRuleUnknown(rawJson: ${_this.rawJson})';
}


}




/// Adds pattern-matching-related methods to [CalendarRuleUnknown].
extension CalendarRuleUnknownPatterns on CalendarRuleUnknown {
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

/// @nodoc
mixin _$IntervalRule {


/// Create a copy of IntervalRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$IntervalRuleCopyWith<IntervalRule> get copyWith => _$IntervalRuleCopyWithImpl<IntervalRule>(this as IntervalRule, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as IntervalRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IntervalRule&&(identical(other.every, _this.every) || other.every == _this.every)&&(identical(other.unit, _this.unit) || other.unit == _this.unit));
}


@override
int get hashCode {
  final _this = this as IntervalRule;
  return Object.hash(runtimeType,_this.every,_this.unit);
}

@override
String toString() {
  final _this = this as IntervalRule;
  return 'IntervalRule(every: ${_this.every}, unit: ${_this.unit})';
}


}

/// @nodoc
abstract mixin class $IntervalRuleCopyWith<$Res>  {
  factory $IntervalRuleCopyWith(IntervalRule value, $Res Function(IntervalRule) _then) = _$IntervalRuleCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: IntervalRule._read_every, toJson: IntervalRule._write_every) Every every,@JsonKey(required: true, disallowNullValue: true, fromJson: IntervalRule._read_unit, toJson: IntervalRule._write_unit) IntervalUnit unit
});


$EveryCopyWith<$Res> get every;

}
/// @nodoc
class _$IntervalRuleCopyWithImpl<$Res>
    implements $IntervalRuleCopyWith<$Res> {
  _$IntervalRuleCopyWithImpl(this._self, this._then);

  final IntervalRule _self;
  final $Res Function(IntervalRule) _then;

/// Create a copy of IntervalRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? every = null,Object? unit = null,}) {
  return _then(IntervalRule(
every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as Every,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as IntervalUnit,
  ));
}
/// Create a copy of IntervalRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$EveryCopyWith<$Res> get every {
  
  return $EveryCopyWith<$Res>(_self.every, (value) {
    return _then(_self.copyWith(every: value));
  });
}
}


/// Adds pattern-matching-related methods to [IntervalRule].
extension IntervalRulePatterns on IntervalRule {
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

/// @nodoc
mixin _$WeekdaysRule {


/// Create a copy of WeekdaysRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WeekdaysRuleCopyWith<WeekdaysRule> get copyWith => _$WeekdaysRuleCopyWithImpl<WeekdaysRule>(this as WeekdaysRule, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as WeekdaysRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WeekdaysRule&&(identical(other.every, _this.every) || other.every == _this.every)&&const DeepCollectionEquality().equals(other.weekdays, _this.weekdays));
}


@override
int get hashCode {
  final _this = this as WeekdaysRule;
  return Object.hash(runtimeType,_this.every,const DeepCollectionEquality().hash(_this.weekdays));
}

@override
String toString() {
  final _this = this as WeekdaysRule;
  return 'WeekdaysRule(every: ${_this.every}, weekdays: ${_this.weekdays})';
}


}

/// @nodoc
abstract mixin class $WeekdaysRuleCopyWith<$Res>  {
  factory $WeekdaysRuleCopyWith(WeekdaysRule value, $Res Function(WeekdaysRule) _then) = _$WeekdaysRuleCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: WeekdaysRule._read_every, toJson: WeekdaysRule._write_every) Every every,@JsonKey(required: true, disallowNullValue: true, fromJson: WeekdaysRule._read_weekdays, toJson: WeekdaysRule._write_weekdays) List<Weekday> weekdays
});


$EveryCopyWith<$Res> get every;

}
/// @nodoc
class _$WeekdaysRuleCopyWithImpl<$Res>
    implements $WeekdaysRuleCopyWith<$Res> {
  _$WeekdaysRuleCopyWithImpl(this._self, this._then);

  final WeekdaysRule _self;
  final $Res Function(WeekdaysRule) _then;

/// Create a copy of WeekdaysRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? every = null,Object? weekdays = null,}) {
  return _then(WeekdaysRule(
every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as Every,weekdays: null == weekdays ? _self.weekdays : weekdays // ignore: cast_nullable_to_non_nullable
as List<Weekday>,
  ));
}
/// Create a copy of WeekdaysRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$EveryCopyWith<$Res> get every {
  
  return $EveryCopyWith<$Res>(_self.every, (value) {
    return _then(_self.copyWith(every: value));
  });
}
}


/// Adds pattern-matching-related methods to [WeekdaysRule].
extension WeekdaysRulePatterns on WeekdaysRule {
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

/// @nodoc
mixin _$DayOfMonthRule {


/// Create a copy of DayOfMonthRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DayOfMonthRuleCopyWith<DayOfMonthRule> get copyWith => _$DayOfMonthRuleCopyWithImpl<DayOfMonthRule>(this as DayOfMonthRule, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as DayOfMonthRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DayOfMonthRule&&(identical(other.every, _this.every) || other.every == _this.every)&&(identical(other.day, _this.day) || other.day == _this.day));
}


@override
int get hashCode {
  final _this = this as DayOfMonthRule;
  return Object.hash(runtimeType,_this.every,_this.day);
}

@override
String toString() {
  final _this = this as DayOfMonthRule;
  return 'DayOfMonthRule(every: ${_this.every}, day: ${_this.day})';
}


}

/// @nodoc
abstract mixin class $DayOfMonthRuleCopyWith<$Res>  {
  factory $DayOfMonthRuleCopyWith(DayOfMonthRule value, $Res Function(DayOfMonthRule) _then) = _$DayOfMonthRuleCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: DayOfMonthRule._read_every, toJson: DayOfMonthRule._write_every) Every every,@JsonKey(required: true, disallowNullValue: true, fromJson: DayOfMonthRule._read_day, toJson: DayOfMonthRule._write_day) int day
});


$EveryCopyWith<$Res> get every;

}
/// @nodoc
class _$DayOfMonthRuleCopyWithImpl<$Res>
    implements $DayOfMonthRuleCopyWith<$Res> {
  _$DayOfMonthRuleCopyWithImpl(this._self, this._then);

  final DayOfMonthRule _self;
  final $Res Function(DayOfMonthRule) _then;

/// Create a copy of DayOfMonthRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? every = null,Object? day = null,}) {
  return _then(DayOfMonthRule(
every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as Every,day: null == day ? _self.day : day // ignore: cast_nullable_to_non_nullable
as int,
  ));
}
/// Create a copy of DayOfMonthRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$EveryCopyWith<$Res> get every {
  
  return $EveryCopyWith<$Res>(_self.every, (value) {
    return _then(_self.copyWith(every: value));
  });
}
}


/// Adds pattern-matching-related methods to [DayOfMonthRule].
extension DayOfMonthRulePatterns on DayOfMonthRule {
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

/// @nodoc
mixin _$NthWeekdayRule {


/// Create a copy of NthWeekdayRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NthWeekdayRuleCopyWith<NthWeekdayRule> get copyWith => _$NthWeekdayRuleCopyWithImpl<NthWeekdayRule>(this as NthWeekdayRule, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as NthWeekdayRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NthWeekdayRule&&(identical(other.every, _this.every) || other.every == _this.every)&&(identical(other.ordinal, _this.ordinal) || other.ordinal == _this.ordinal)&&(identical(other.weekday, _this.weekday) || other.weekday == _this.weekday));
}


@override
int get hashCode {
  final _this = this as NthWeekdayRule;
  return Object.hash(runtimeType,_this.every,_this.ordinal,_this.weekday);
}

@override
String toString() {
  final _this = this as NthWeekdayRule;
  return 'NthWeekdayRule(every: ${_this.every}, ordinal: ${_this.ordinal}, weekday: ${_this.weekday})';
}


}

/// @nodoc
abstract mixin class $NthWeekdayRuleCopyWith<$Res>  {
  factory $NthWeekdayRuleCopyWith(NthWeekdayRule value, $Res Function(NthWeekdayRule) _then) = _$NthWeekdayRuleCopyWithImpl;
@useResult
$Res call({
@JsonKey(required: true, fromJson: NthWeekdayRule._read_every, toJson: NthWeekdayRule._write_every) Every every,@JsonKey(required: true, disallowNullValue: true, fromJson: NthWeekdayRule._read_ordinal, toJson: NthWeekdayRule._write_ordinal) NthWeekdayRuleOrdinal ordinal,@JsonKey(required: true, disallowNullValue: true, fromJson: NthWeekdayRule._read_weekday, toJson: NthWeekdayRule._write_weekday) Weekday weekday
});


$EveryCopyWith<$Res> get every;

}
/// @nodoc
class _$NthWeekdayRuleCopyWithImpl<$Res>
    implements $NthWeekdayRuleCopyWith<$Res> {
  _$NthWeekdayRuleCopyWithImpl(this._self, this._then);

  final NthWeekdayRule _self;
  final $Res Function(NthWeekdayRule) _then;

/// Create a copy of NthWeekdayRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? every = null,Object? ordinal = null,Object? weekday = null,}) {
  return _then(NthWeekdayRule(
every: null == every ? _self.every : every // ignore: cast_nullable_to_non_nullable
as Every,ordinal: null == ordinal ? _self.ordinal : ordinal // ignore: cast_nullable_to_non_nullable
as NthWeekdayRuleOrdinal,weekday: null == weekday ? _self.weekday : weekday // ignore: cast_nullable_to_non_nullable
as Weekday,
  ));
}
/// Create a copy of NthWeekdayRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$EveryCopyWith<$Res> get every {
  
  return $EveryCopyWith<$Res>(_self.every, (value) {
    return _then(_self.copyWith(every: value));
  });
}
}


/// Adds pattern-matching-related methods to [NthWeekdayRule].
extension NthWeekdayRulePatterns on NthWeekdayRule {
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
