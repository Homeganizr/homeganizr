package main

import (
	"encoding/json"
	"maps"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// edgeControls are control characters that normalisation used to trim away
// (the line and paragraph breaks and the spaces that are controls) and ones
// it never trimmed. At either edge of a place name or a task title each makes
// the text refused: the text is judged as it was sent.
var edgeControls = map[string]string{
	"null":                "\u0000",
	"bell":                "\u0007",
	"tab":                 "\t",
	"line feed":           "\n",
	"vertical tab":        "\u000b",
	"form feed":           "\u000c",
	"carriage return":     "\r",
	"escape":              "\u001b",
	"next line":           "\u0085",
	"line separator":      "\u2028",
	"paragraph separator": "\u2029",
}

// A place name, a task title or an agent token name with a control character at its start or at
// its end is refused over HTTP and over MCP, with the field note a name or a
// title with a control character inside gets.
func TestAControlCharacterAtAnEdgeIsRefusedOverHTTPAndMCP(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	cookie := s.createHousehold(t, "ada@example.com", "en")
	places := placesAPI{s, cookie}
	tasks := tasksAPI{s, cookie}
	token := agentsAPI{s, cookie}.create(t, `{"name":"Helper","access":"read_write"}`).Secret
	session := agent(t, s.served(t), token)

	home := places.home(t)
	kitchen := places.create(t, "Kitchen")
	task := tasks.create(t, taskBody(t, "Water the plants", "noDate", "", nil))
	taskPath := "/api/v1/tasks/" + task.ID
	placePath := "/api/v1/places/" + kitchen.Id.String()

	// The note is the one for a control character inside the text.
	inner := requireRefusal(t, places.do(t, http.MethodPost, "/api/v1/places", withParent(home, `{"name":"Kit\tchen"}`)), http.StatusUnprocessableEntity, "invalid_name")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidPlaceNameCharacters, nil), inner.Message)
	innerTitle := requireRefusal(t, tasks.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Wa\tter", "noDate", "", nil)), http.StatusUnprocessableEntity, "invalid_title")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidTitleCharacters, nil), innerTitle.Message)

	schedule := map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}}
	for name, c := range edgeControls {
		for where, wrap := range map[string]func(string) string{
			"at the start": func(s string) string { return c + s },
			"at the end":   func(s string) string { return s + c },
		} {
			t.Run(name+" "+where, func(t *testing.T) {
				placeName, title := wrap("Garage"), wrap("Sweep the floor")
				body := func(field, value string) string {
					raw, err := json.Marshal(map[string]string{field: value})
					require.NoError(t, err)
					return string(raw)
				}

				// Over HTTP.
				place := requireRefusal(t, places.do(t, http.MethodPost, "/api/v1/places", withParent(home, body("name", placeName))), http.StatusUnprocessableEntity, "invalid_name")
				assert.Equal(t, inner.Message, place.Message)
				place = requireRefusal(t, places.do(t, http.MethodPatch, placePath, body("name", placeName)), http.StatusUnprocessableEntity, "invalid_name")
				assert.Equal(t, inner.Message, place.Message)
				created := requireRefusal(t, tasks.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, title, "noDate", "", nil)), http.StatusUnprocessableEntity, "invalid_title")
				assert.Equal(t, innerTitle.Message, created.Message)
				updated := requireRefusal(t, tasks.do(t, http.MethodPut, taskPath, taskBody(t, title, "noDate", "", nil)), http.StatusUnprocessableEntity, "invalid_title")
				assert.Equal(t, innerTitle.Message, updated.Message)

				// Over MCP, the same refusal with the same note.
				for tool, args := range map[string]map[string]any{
					"create_place": {"body": map[string]any{"parent_id": home.String(), "name": placeName}},
					"rename_place": {"placeId": kitchen.Id.String(), "body": map[string]any{"name": placeName}},
				} {
					assert.Equal(t, "invalid_name", toolCode(t, session, tool, args), tool)
					_, text := useTool(t, session, tool, args)
					var e gen.Error
					require.NoError(t, json.Unmarshal([]byte(text), &e))
					assert.Equal(t, inner.Message, e.Message, tool)
				}
				for tool, args := range map[string]map[string]any{
					"create_task": {"body": map[string]any{"title": title, "schedule": schedule}},
					"update_task": {"taskId": task.ID, "body": map[string]any{"title": title, "schedule": schedule}},
				} {
					assert.Equal(t, "invalid_title", toolCode(t, session, tool, args), tool)
					_, text := useTool(t, session, tool, args)
					var e gen.Error
					require.NoError(t, json.Unmarshal([]byte(text), &e))
					assert.Equal(t, innerTitle.Message, e.Message, tool)
				}
			})
		}
	}

	// Agent token names, over HTTP only: no tool creates a token.
	agents := agentsAPI{s, cookie}
	for name, c := range edgeControls {
		for where, tokenName := range map[string]string{"at the start": c + "Robot", "at the end": "Robot" + c} {
			body, err := json.Marshal(map[string]string{"name": tokenName, "access": "read_write"})
			require.NoError(t, err)
			rec := agents.do(t, http.MethodPost, agentTokensPath, string(body))
			e := requireRefusal(t, rec, http.StatusUnprocessableEntity, "invalid_name")
			assert.NotEmpty(t, e.Message, name+" "+where)
		}
	}
	assert.Len(t, agents.list(t), 1, "only the helper")

	// Nothing was stored, and what was there is unchanged.
	assert.Len(t, places.rooms(t), 1)
	assert.Equal(t, "Kitchen", places.rooms(t)[0].Name)
	assert.Equal(t, []string{"Water the plants"}, titles(tasks.now(t).AnyTime))

	// Names and titles that are fine stay fine: inner spaces, and spaces
	// around the text, which are trimmed.
	assert.Equal(t, "Guest room", places.create(t, "  Guest   room ").Name)
	isError, text := useTool(t, session, "create_place", map[string]any{"body": map[string]any{"parent_id": home.String(), "name": "\u00a0Hall\u3000"}})
	require.False(t, isError, text)
	assert.Equal(t, "Dishes after dinner", tasks.create(t, taskBody(t, " Dishes   after dinner ", "noDate", "", nil)).Title)
}

// A person's name with a control character or a line or paragraph separator
// at either edge is refused, not trimmed, at the first run and on an
// invite; spaces of any width at the ends are still dropped.
func TestAPersonsNameWithAControlCharacterAtAnEdgeIsRefused(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, appConfig(testHTTPConfig()))
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	fresh := newAppStack(t, appConfig(testHTTPConfig()))

	controls := map[string]string{"start of heading": "\u0001"}
	maps.Copy(controls, edgeControls)
	for name, c := range controls {
		for where, person := range map[string]string{"at the start": c + "Kim", "at the end": "Kim" + c} {
			t.Run(name+" "+where, func(t *testing.T) {
				firstRun := fresh.call(t, http.MethodPost, setupPath,
					setupBody(t, testSetupCode, person, "bea@example.com", testPassword, "Europe/Paris", "en"))
				requireRefusal(t, firstRun, http.StatusUnprocessableEntity, "invalid_name")
				invite := ada.do(t, http.MethodPost, "/api/v1/invites", inviteBody(t, person, "kim@example.com"))
				requireRefusal(t, invite, http.StatusUnprocessableEntity, "invalid_name")
			})
		}
	}
	assert.Empty(t, ada.invites(t), "no invite was stored")
	s.noMail(t)

	assert.Equal(t, "Kim Lee", ada.invite(t, "\u00a0 Kim Lee\u3000", "kim@example.com").Name)
}
