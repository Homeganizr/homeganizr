package config

import (
	"cmp"
	"fmt"
	"log/slog"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"time"
)

// LogValue is the effective configuration as one group, keyed like the
// configuration (dashes as underscores), secrets masked by their own types.
// It is built from the struct, so a field added later is logged without
// anyone remembering to add it here, and masked if its type masks itself.
//
// Every kind is handled: structs and pointers are walked, slices, arrays and
// maps with string keys become groups (keyed by index or by map key).
// Numbers, bools and durations are shown. A string is shown only as a struct
// field (the guard test makes sure each is known to be harmless); inside a
// slice, array or map it is masked. Anything else ([]byte, interfaces, maps
// with other keys, channels, functions, complex numbers) is masked: what the
// code does not know how to classify is never shown.
func (c Config) LogValue() slog.Value { return structValue(reflect.ValueOf(c)) }

var (
	logValuerType = reflect.TypeFor[slog.LogValuer]()
	durationType  = reflect.TypeFor[time.Duration]()
)

func structValue(v reflect.Value) slog.Value {
	t := v.Type()
	attrs := make([]slog.Attr, 0, t.NumField())
	for i := range t.NumField() {
		f := t.Field(i)
		if !f.IsExported() {
			continue
		}
		key, _, _ := strings.Cut(f.Tag.Get("mapstructure"), ",")
		if key == "" {
			key = f.Name
		}
		// The keys are the configuration's own, from the struct tags.
		attrs = append(attrs, slog.Attr{Key: strings.ReplaceAll(key, "-", "_"), Value: fieldValue(v.Field(i), true)}) //nolint:sloglint // see above
	}
	return slog.GroupValue(attrs...)
}

// fieldValue is the logged value of v. plainString says whether a string is
// shown: true for a struct field, false inside a container.
func fieldValue(v reflect.Value, plainString bool) slog.Value {
	t := v.Type()
	if t.Kind() == reflect.Pointer {
		if v.IsNil() {
			return slog.AnyValue(nil)
		}
		return fieldValue(v.Elem(), plainString)
	}
	if lv, ok := logValuer(v); ok {
		return lv.LogValue()
	}
	if t == durationType {
		return slog.StringValue(time.Duration(v.Int()).String())
	}
	switch t.Kind() {
	case reflect.Bool:
		return slog.BoolValue(v.Bool())
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		return slog.Int64Value(v.Int())
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64:
		return slog.Uint64Value(v.Uint())
	case reflect.Float32, reflect.Float64:
		return slog.Float64Value(v.Float())
	case reflect.String:
		if plainString {
			return slog.StringValue(v.String())
		}
	case reflect.Struct:
		return structValue(v)
	case reflect.Slice, reflect.Array:
		if t.Elem().Kind() == reflect.Uint8 {
			break // bytes: a key, a certificate
		}
		attrs := make([]slog.Attr, 0, v.Len())
		for i := range v.Len() {
			attrs = append(attrs, slog.Attr{Key: strconv.Itoa(i), Value: fieldValue(v.Index(i), false)}) //nolint:sloglint // index keys
		}
		return slog.GroupValue(attrs...)
	case reflect.Map:
		return mapValue(v)
	}
	return slog.StringValue(redacted)
}

// mapValue is a map as a group of {key, value} pairs keyed by position: a
// key is classified and masked like a value (a plain string key is masked,
// a masking type masks itself), so it cannot be a group key itself. The
// order is that of the masked keys, then of the values.
func mapValue(v reflect.Value) slog.Value {
	type pair struct{ key, value slog.Value }
	pairs := make([]pair, 0, v.Len())
	for it := v.MapRange(); it.Next(); {
		pairs = append(pairs, pair{fieldValue(it.Key(), false).Resolve(), fieldValue(it.Value(), false).Resolve()})
	}
	slices.SortFunc(pairs, func(a, b pair) int {
		return cmp.Or(strings.Compare(a.key.String(), b.key.String()), strings.Compare(a.value.String(), b.value.String()))
	})
	attrs := make([]slog.Attr, 0, len(pairs))
	for i, p := range pairs {
		attrs = append(attrs, slog.Attr{Key: strconv.Itoa(i), Value: slog.GroupValue( //nolint:sloglint // index keys
			slog.Attr{Key: keyMapKey, Value: p.key},
			slog.Attr{Key: keyMapValue, Value: p.value},
		)})
	}
	return slog.GroupValue(attrs...)
}

// Keys of a map entry in the logged configuration.
const (
	keyMapKey   = "key"
	keyMapValue = "value"
)

// logValuer returns v as a slog.LogValuer whether the method has a value or
// a pointer receiver, so that a masking type masks itself either way.
func logValuer(v reflect.Value) (slog.LogValuer, bool) {
	t := v.Type()
	if t.Implements(logValuerType) {
		lv, ok := v.Interface().(slog.LogValuer)
		return lv, ok
	}
	if reflect.PointerTo(t).Implements(logValuerType) {
		p := reflect.New(t)
		p.Elem().Set(v)
		lv, ok := p.Interface().(slog.LogValuer)
		return lv, ok
	}
	return nil, false
}

// ambiguousDSNs checks every DSN in v (a struct, walked like LogValue walks
// it: nested structs, pointers, slices, arrays, map values) and returns one
// error per DSN that does not split as meant. path names the field as the
// configuration does; a map key is named "{key}" and a map value "{}" (a key may be secret).
// The error never quotes the value.
func ambiguousDSNs(v reflect.Value, path string) []error {
	if v.Type() == reflect.TypeFor[DSN]() {
		if why := DSN(v.String()).ambiguity(); why != "" {
			return []error{fmt.Errorf("%s is refused: it has %s; if that character belongs to the user or password, percent-encode it there (/ %%2F, ? %%3F, # %%23, @ %%40)", path, why)}
		}
		return nil
	}
	var errs []error
	switch v.Kind() {
	case reflect.Pointer, reflect.Interface:
		if !v.IsNil() {
			errs = ambiguousDSNs(v.Elem(), path)
		}
	case reflect.Struct:
		t := v.Type()
		for i := range t.NumField() {
			f := t.Field(i)
			if !f.IsExported() {
				continue
			}
			key, _, _ := strings.Cut(f.Tag.Get("mapstructure"), ",")
			if key == "" {
				key = f.Name
			}
			if path != "" {
				key = path + "." + key
			}
			errs = append(errs, ambiguousDSNs(v.Field(i), key)...)
		}
	case reflect.Slice, reflect.Array:
		for i := range v.Len() {
			errs = append(errs, ambiguousDSNs(v.Index(i), path+"["+strconv.Itoa(i)+"]")...)
		}
	case reflect.Map:
		for it := v.MapRange(); it.Next(); {
			errs = append(errs, ambiguousDSNs(it.Key(), path+"{key}")...)
			errs = append(errs, ambiguousDSNs(it.Value(), path+"{}")...)
		}
	}
	return errs
}
