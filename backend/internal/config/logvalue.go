package config

import (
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
	if t.Implements(logValuerType) {
		return v.Interface().(slog.LogValuer).LogValue() //nolint:forcetypeassert // checked by Implements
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
		if t.Key().Kind() != reflect.String {
			break
		}
		keys := v.MapKeys()
		slices.SortFunc(keys, func(a, b reflect.Value) int { return strings.Compare(a.String(), b.String()) })
		attrs := make([]slog.Attr, 0, len(keys))
		for _, k := range keys {
			attrs = append(attrs, slog.Attr{Key: k.String(), Value: fieldValue(v.MapIndex(k), false)}) //nolint:sloglint // map keys, classified by the guard test
		}
		return slog.GroupValue(attrs...)
	}
	return slog.StringValue(redacted)
}
