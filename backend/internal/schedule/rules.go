package schedule

import "time"

// onOrAfter returns the first rule date on or after x, never before From and
// never after End. ok is false when there is none.
func (c Calendar) onOrAfter(x Date) (Date, bool) {
	x = maxDate(x, c.From)
	if !x.Valid() {
		return Date{}, false
	}
	var r Date
	var ok bool
	switch c.Pattern {
	case EveryInterval:
		r, ok = c.intervalOnOrAfter(x)
	case ChosenWeekdays:
		r, ok = c.weekdaysOnOrAfter(x)
	case DayOfMonth:
		r, ok = c.monthlyOnOrAfter(x, func(y int, m time.Month) int {
			return min(c.DayOfMonth, DaysIn(y, m))
		})
	case NthWeekday:
		r, ok = c.monthlyOnOrAfter(x, func(y int, m time.Month) int {
			return nthWeekday(y, m, c.Ordinal, *c.Weekday)
		})
	}
	if !ok || !r.Valid() || (!c.End.IsZero() && r.After(c.End)) {
		return Date{}, false
	}
	return r, true
}

// after returns the first rule date strictly after d.
func (c Calendar) after(d Date) (Date, bool) { return c.onOrAfter(d.AddDays(1)) }

func (c Calendar) intervalOnOrAfter(x Date) (Date, bool) {
	iv := Interval{Every: c.Every, Unit: c.Unit}
	if step := iv.fixedDays(); step > 0 {
		k := ceilDiv(c.From.DaysUntil(x), step)
		return iv.add(c.From, k), true
	}
	months := c.Every
	if c.Unit == Years {
		months *= 12
	}
	// Always counted from the anchor, so the 31st never drifts.
	k := ceilDiv(monthIndex(x)-monthIndex(c.From), months)
	r := c.From.AddMonths(k * months)
	if r.Before(x) {
		r = c.From.AddMonths((k + 1) * months)
	}
	return r, true
}

// mondayOf returns the Monday starting d's week.
func mondayOf(d Date) Date { return d.AddDays(-mod(int(d.Weekday())+6, 7)) }

func (c Calendar) weekdaysOnOrAfter(x Date) (Date, bool) {
	var chosen [7]bool
	for _, w := range c.Weekdays {
		chosen[w] = true
	}
	week0 := mondayOf(c.From)
	w := week0.DaysUntil(mondayOf(x)) / 7
	if w%c.Every != 0 {
		w = ceilDiv(w, c.Every) * c.Every
		x = week0.AddDays(7 * w)
	}
	// Scan the rest of this valid week, then the whole next valid week.
	for range 2 {
		end := week0.AddDays(7*w + 6)
		for d := x; !d.After(end); d = d.AddDays(1) {
			if chosen[d.Weekday()] {
				return d, true
			}
		}
		w += c.Every
		x = week0.AddDays(7 * w)
	}
	return Date{}, false // unreachable with at least one weekday chosen
}

// monthlyOnOrAfter returns the rule date in the first month of the cycle
// (the month of From, then every Every months) that is on or after x. day
// returns the rule's day in a month; every month has one. The first cycle
// month not before x's month is enough unless its rule day is earlier in
// x's own month, in which case the next cycle month is.
func (c Calendar) monthlyOnOrAfter(x Date, day func(int, time.Month) int) (Date, bool) {
	k := ceilDiv(monthIndex(x)-monthIndex(c.From), c.Every)
	for i := range 2 {
		y, m := monthFromIndex(monthIndex(c.From) + (k+i)*c.Every)
		if y > maxYear {
			return Date{}, false
		}
		if r := (Date{Year: y, Month: m, Day: day(y, m)}); !r.Before(x) {
			return r, true
		}
	}
	return Date{}, false // unreachable: the second month is after x's month
}

// nthWeekday returns the day of the month of the ordinal-th (1 to 4)
// weekday wd, or of the last one when ordinal is Last. Every month has a
// first to fourth of each weekday.
func nthWeekday(y int, m time.Month, ordinal int, wd time.Weekday) int {
	n := DaysIn(y, m)
	if ordinal == Last {
		lw := Date{Year: y, Month: m, Day: n}.Weekday()
		return n - mod(int(lw)-int(wd), 7)
	}
	fw := Date{Year: y, Month: m, Day: 1}.Weekday()
	return 1 + mod(int(wd)-int(fw), 7) + (ordinal-1)*7
}
