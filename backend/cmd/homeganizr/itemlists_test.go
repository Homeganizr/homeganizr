package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

const (
	expiringPath = "/api/v1/expiring-items"
	lowPath      = "/api/v1/low-items"
)

// located writes each item of a list as "Home > ... : name".
func located(items []gen.LocatedItem) []string {
	out := []string{}
	for _, item := range items {
		names := make([]string, len(item.Path))
		for i, step := range item.Path {
			names[i] = step.Name
		}
		out = append(out, strings.Join(names, " > ")+" : "+item.Name)
	}
	return out
}

func (p placesAPI) expiring(t *testing.T) gen.ExpiringItems {
	t.Helper()
	return decodeAs[gen.ExpiringItems](t, p.do(t, http.MethodGet, expiringPath, ""), http.StatusOK)
}

func (p placesAPI) low(t *testing.T) gen.LowItems {
	t.Helper()
	return decodeAs[gen.LowItems](t, p.do(t, http.MethodGet, lowPath, ""), http.StatusOK)
}

// The stack's clock is at 2026-12-05 09:00 UTC; the household is in Paris.
func TestTheItemsExpiringSoon(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	assert.JSONEq(t, `{"today":"2026-12-05","items":[],"more":false}`, api.do(t, http.MethodGet, expiringPath, "").Body.String())

	garage := api.create(t, "Garage")
	for name, date := range map[string]string{
		"Week": "2026-12-12", "Too far": "2026-12-13", "Yesterday": "2026-12-04", "Long ago": "1999-01-01",
		"écrous": "2026-12-05", "Eau": "2026-12-05",
	} {
		api.addItem(t, garage.Id, name, `,"expires_on":"`+date+`"`)
	}
	api.addItem(t, garage.Id, "No date", "")
	milk := api.addItem(t, home, "Milk", `,"notes":"secret","quantity":1,"minimum":2,"expires_on":"2026-12-06"`)

	got := api.expiring(t)
	assert.Equal(t, []string{
		"Home > Garage : Long ago", "Home > Garage : Yesterday", "Home > Garage : Eau", "Home > Garage : écrous",
		"Home : Milk", "Home > Garage : Week",
	}, located(got.Items))
	assert.False(t, got.More)
	raw := api.do(t, http.MethodGet, expiringPath, "").Body.String()
	assert.NotContains(t, raw, "secret", "no notes")
	item, err := json.Marshal(got.Items[4])
	require.NoError(t, err)
	assert.JSONEq(t, `{"id":"`+milk.Id.String()+`","place_id":"`+home.String()+`","name":"Milk","quantity":1,"minimum":2,"expires_on":"2026-12-06",
		"path":[{"id":"`+home.String()+`","name":"Home"}]}`, string(item))
}

// At 11:00 UTC on the 5th it is the 6th on Kiritimati (UTC+14) and still the
// 4th twelve hours west of Greenwich: neither household's day is UTC's.
func TestExpiringSoonCountsFromTheHouseholdsDay(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	s.clock.Advance(2 * time.Hour)
	east := placesAPI(s.householdIn(t, "east@example.com", "Pacific/Kiritimati"))
	west := placesAPI(s.householdIn(t, "west@example.com", "Etc/GMT+12"))
	for _, api := range []placesAPI{east, west} {
		home := api.home(t)
		for _, day := range []string{"11", "12", "13", "14"} {
			api.addItem(t, home, "Day "+day, `,"expires_on":"2026-12-`+day+`"`)
		}
	}
	got := east.expiring(t)
	assert.Equal(t, "2026-12-06", got.Today.String())
	assert.Equal(t, []string{"Home : Day 11", "Home : Day 12", "Home : Day 13"}, located(got.Items))
	got = west.expiring(t)
	assert.Equal(t, "2026-12-04", got.Today.String())
	assert.Equal(t, []string{"Home : Day 11"}, located(got.Items))
}

func TestTheItemsRunningLow(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	assert.JSONEq(t, `{"items":[],"more":false}`, api.do(t, http.MethodGet, lowPath, "").Body.String())
	pantry := api.create(t, "Pantry")

	rice := api.addItem(t, pantry.Id, "Rice", `,"quantity":1,"minimum":2`)
	api.addItem(t, pantry.Id, "Salt", `,"quantity":2,"minimum":2`)
	api.addItem(t, pantry.Id, "Oil", `,"minimum":2`)
	api.addItem(t, pantry.Id, "Tea", `,"quantity":0`)
	api.addItem(t, pantry.Id, "Nothing", `,"quantity":0,"minimum":0`)
	api.addItem(t, home, "Écrous", `,"quantity":0,"minimum":1`)

	assert.Equal(t, []string{"Home : Écrous", "Home > Pantry : Rice"}, located(api.low(t).Items))
	require.Equal(t, http.StatusOK, api.count(t, rice.Id, 1).Code)
	assert.Equal(t, []string{"Home : Écrous"}, located(api.low(t).Items))
	require.Equal(t, http.StatusOK, api.count(t, rice.Id, -1).Code)
	assert.Len(t, api.low(t).Items, 2)
}

func TestTheItemListsFollowDeletions(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	garage := api.create(t, "Garage")
	cupboard := api.add(t, garage.Id, "Cupboard")
	const onBoth = `,"quantity":1,"minimum":2,"expires_on":"2026-12-05"`
	gone := api.addItem(t, cupboard.Id, "Gone", onBoth)
	api.addItem(t, cupboard.Id, "Glue", onBoth)
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(gone.Id), "").Code)

	for _, step := range []struct {
		remove gen.Place
		want   string
	}{{cupboard, "Home > Garage : Glue"}, {garage, "Home : Glue"}} {
		require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+step.remove.Id.String(), "").Code)
		assert.Equal(t, []string{step.want}, located(api.expiring(t).Items))
		assert.Equal(t, []string{step.want}, located(api.low(t).Items))
	}
}

func TestTheItemListsAreCapped(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	for i := range 200 {
		api.addItem(t, home, fmt.Sprintf("Item %03d", i), `,"quantity":0,"minimum":1,"expires_on":"2026-12-05"`)
	}
	assert.False(t, api.expiring(t).More, "exactly 200")
	assert.False(t, api.low(t).More)
	api.addItem(t, home, "Item 200", `,"quantity":0,"minimum":1,"expires_on":"2026-12-05"`)
	expiring, low := api.expiring(t), api.low(t)
	for _, items := range [][]gen.LocatedItem{expiring.Items, low.Items} {
		require.Len(t, items, 200)
		assert.Equal(t, "Item 000", items[0].Name)
		assert.Equal(t, "Item 199", items[199].Name)
	}
	assert.True(t, expiring.More)
	assert.True(t, low.More)
}

func TestTheItemListsAreTheHouseholdsAlone(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	ada.addItem(t, ada.home(t), "Eggs", `,"quantity":0,"minimum":1,"expires_on":"2026-12-05"`)
	assert.Empty(t, bea.expiring(t).Items)
	assert.Empty(t, bea.low(t).Items)
	assert.Len(t, ada.expiring(t).Items, 1)
	assert.Len(t, ada.low(t).Items, 1)
	for _, path := range []string{expiringPath, lowPath} {
		requireRefusal(t, s.call(t, http.MethodGet, path, ""), http.StatusUnauthorized, "not_signed_in")
	}
}

// A read-only token has both lists; switching the Things group off takes them.
func TestAnAgentReadsTheItemLists(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	owner := agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	api := placesAPI(owner)
	api.addItem(t, api.home(t), "Eggs", `,"quantity":0,"minimum":1,"expires_on":"2026-12-05"`)
	reader := agent(t, s.served(t), owner.create(t, `{"name":"reader","access":"read"}`).Secret)
	lists := []string{"list_expiring_items", "list_low_items"}
	assert.Subset(t, listTools(t, reader), lists)
	for _, tool := range lists {
		isError, text := useTool(t, reader, tool, map[string]any{})
		require.False(t, isError, text)
		assert.Contains(t, text, `"name":"Eggs"`)
	}

	var group []string
	for _, tool := range toolcatalog.All() {
		if tool.Group == "things" {
			group = append(group, tool.Name)
		}
	}
	off, err := json.Marshal(map[string]any{"switch_off": group})
	require.NoError(t, err)
	owner.changeSettings(t, string(off))
	for _, tool := range lists {
		assert.NotContains(t, listTools(t, reader), tool)
		assert.Equal(t, "tool_disabled", toolCode(t, reader, tool, map[string]any{}))
	}
}

func TestANewHouseholdsHomeIsNamedInItsLanguage(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	for lang, want := range map[string]struct{ name, key string }{
		"en": {"Home", "home"}, "fr": {"Maison", "maison"}, "es": {"Casa", "casa"},
	} {
		api := placesAPI{s, s.createHousehold(t, lang+"@example.com", lang)}
		tree := api.tree(t)
		require.Len(t, tree, 1)
		assert.Equal(t, want.name, tree[0].Name, lang)
		var key string
		require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT name_key FROM places WHERE id = $1`, tree[0].Id).Scan(&key))
		assert.Equal(t, want.key, key, lang)
		// And it can still be renamed.
		assert.Equal(t, http.StatusOK, api.do(t, http.MethodPatch, "/api/v1/places/"+tree[0].Id.String(), `{"name":"Flat"}`).Code)
	}
}
