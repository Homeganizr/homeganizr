package toolcatalog_test

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// The groups the catalogue uses are exactly the contract's AgentToolGroup,
// in the order the screen shows them.
func TestGroupsAreTheContractsEnum(t *testing.T) {
	assert.Equal(t, []toolcatalog.Group{"reading", "tasks", "things", "you"}, toolcatalog.Groups())
	for _, g := range toolcatalog.Groups() {
		assert.True(t, gen.AgentToolGroup(g).Valid(), "group %s is in the contract's AgentToolGroup", g)
	}
	for _, tool := range toolcatalog.All() {
		assert.Contains(t, toolcatalog.Groups(), tool.Group, tool.Name)
	}
}

// What the classification decides, on the real contract: every read is in
// "reading" (previewSchedule too, a POST marked as a read) but the reads of
// places and items, which are with their other tools, every change is elsewhere, deleting a task is a change, and the health check is public.
func TestTheContractsClassification(t *testing.T) {
	for _, tool := range toolcatalog.All() {
		assert.Equal(t, tool.ReadOnly && tool.Group != "things", tool.Group == "reading", "%s: only reads are in the reading group", tool.Name)
	}
	things := map[string]bool{} // each tool of the group, and whether it only reads
	for _, tool := range toolcatalog.All() {
		if tool.Group == "things" {
			things[tool.Name] = tool.ReadOnly
		}
	}
	assert.Equal(t, map[string]bool{
		"list_places": true, "create_place": false, "rename_place": false, "move_place": false, "reorder_places": false, "delete_place": false,
		"list_items": true, "get_item": true, "search_things": true, "list_expiring_items": true, "list_low_items": true,
		"create_item": false, "update_item": false, "change_item_quantity": false, "move_item": false, "delete_item": false,
		"set_place_picture": false, "remove_place_picture": false, "set_item_picture": false, "remove_item_picture": false,
	}, things)
	preview, ok := toolcatalog.Lookup("preview_schedule")
	require.True(t, ok)
	assert.True(t, preview.ReadOnly)
	deleteTask, ok := toolcatalog.Lookup("delete_task")
	require.True(t, ok)
	assert.False(t, deleteTask.ReadOnly)
	assert.Equal(t, toolcatalog.Group("tasks"), deleteTask.Group)

	assert.True(t, toolcatalog.Public("get_health"))
	_, ok = toolcatalog.Lookup("get_health")
	assert.False(t, ok, "a public tool is not one a token is given")
	for _, kept := range []string{"sign_in", "create_agent_token", "update_agent_settings", "create_invite", "remove_member",
		"change_my_password", "request_my_email_change", "get_my_email_change", "cancel_my_email_change", "confirm_email_change"} {
		_, ok := toolcatalog.Lookup(kept)
		assert.False(t, ok, "%s is kept off MCP", kept)
		assert.False(t, toolcatalog.Public(kept))
	}
}

func TestOrder(t *testing.T) {
	assert.Equal(t, []string{"get_now", "delete_task", "rename_place"},
		toolcatalog.Order([]string{"rename_place", "no_such_tool", "delete_task", "get_now", "delete_task"}))
	assert.Empty(t, toolcatalog.Order(nil))
}

// All returns a copy: a caller cannot change the catalogue.
func TestAllIsACopy(t *testing.T) {
	all := toolcatalog.All()
	all[0].Name = "changed"
	assert.NotEqual(t, "changed", toolcatalog.All()[0].Name)
}
