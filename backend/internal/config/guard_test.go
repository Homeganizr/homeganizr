package config_test

import (
	"log/slog"
	"reflect"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

// maskingTypes mask themselves when logged.
var maskingTypes = map[reflect.Type]bool{
	reflect.TypeFor[config.DSN]():          true,
	reflect.TypeFor[config.MaskedString](): true,
}

// unclassified walks t, through structs, pointers, slices, arrays and maps,
// and returns the path of every leaf that is neither a masking type, nor a
// number, a bool or a duration, nor a string listed in plain. A slice or
// array element is "path[]", a map key "path{key}" and a map value "path{}".
func unclassified(t reflect.Type, path string, plain map[string]bool) []string {
	if maskingTypes[t] || t == reflect.TypeFor[time.Duration]() {
		return nil
	}
	switch t.Kind() {
	case reflect.Bool, reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64,
		reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Float32, reflect.Float64:
		return nil
	case reflect.String:
		if plain[path] {
			return nil
		}
	case reflect.Pointer:
		return unclassified(t.Elem(), path, plain)
	case reflect.Slice, reflect.Array:
		if t.Elem().Kind() == reflect.Uint8 {
			return []string{path} // bytes: a key, a certificate
		}
		return unclassified(t.Elem(), path+"[]", plain)
	case reflect.Map:
		return append(unclassified(t.Key(), path+"{key}", plain), unclassified(t.Elem(), path+"{}", plain)...)
	case reflect.Struct:
		var out []string
		for i := range t.NumField() {
			f := t.Field(i)
			if !f.IsExported() {
				continue
			}
			p := f.Name
			if path != "" {
				p = path + "." + f.Name
			}
			out = append(out, unclassified(f.Type, p, plain)...)
		}
		return out
	}
	return []string{path} // interfaces, channels, functions, complex numbers, ...
}

// Every leaf of the configuration is classified: a masking type, a number,
// a bool, a duration, or a string known to be harmless. A field added later
// with any other leaf type fails here until it is classified.
func TestEveryConfigLeafIsClassified(t *testing.T) {
	assert.Empty(t, unclassified(reflect.TypeFor[config.Config](), "", plainStrings))
}

// A masking type masks itself when logged, whatever its receiver.
func TestMaskingTypesMaskThemselves(t *testing.T) {
	lv := reflect.TypeFor[slog.LogValuer]()
	for typ := range maskingTypes {
		assert.True(t, typ.Implements(lv) || reflect.PointerTo(typ).Implements(lv), typ.String())
	}
}

type smtpConfig struct{ URL config.DSN }

type overlay struct {
	Replicas   []config.DSN
	SessionKey []byte
	Headers    map[string]string
	SMTP       *smtpConfig
	Hook       any
	Nested     struct{ Token string }
	Weights    map[config.DSN]int
}

// The guard flags what a reviewer could add without thinking: bytes, a map
// of strings, an interface, a nested plain string. A slice of DSN and a
// pointer to a struct of DSN are classified.
func TestTheGuardFlagsUnclassifiedLeaves(t *testing.T) {
	assert.ElementsMatch(t,
		[]string{"SessionKey", "Headers{key}", "Headers{}", "Hook", "Nested.Token"},
		unclassified(reflect.TypeFor[overlay](), "", nil))
}
