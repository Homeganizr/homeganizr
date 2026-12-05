package mcp

import (
	"encoding/json"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCaptureRecordsStatusAndBody(t *testing.T) {
	res, err := capture(func(w http.ResponseWriter) error {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, err := w.Write([]byte(`{"a":1}` + "\n"))
		return err
	})
	require.NoError(t, err)
	assert.Equal(t, http.StatusCreated, res.status)
	assert.JSONEq(t, `{"a":1}`, string(res.body))

	res, err = capture(func(w http.ResponseWriter) error {
		w.WriteHeader(http.StatusNoContent)
		return nil
	})
	require.NoError(t, err)
	assert.Equal(t, http.StatusNoContent, res.status)
	assert.Empty(t, res.body)
}

func TestDecodeArgumentsMatchesJSONNames(t *testing.T) {
	var req struct {
		ThingID string `json:"thingId"`
		Body    *struct {
			Name string `json:"name"`
		}
	}
	var params struct {
		DryRun *bool `json:"dryRun,omitempty"`
	}
	args := json.RawMessage(`{"thingId":"t1","dryRun":true,"body":{"name":"lamp"}}`)
	require.NoError(t, decodeArguments(args, &req))
	require.NoError(t, decodeArguments(args, &params))
	assert.Equal(t, "t1", req.ThingID)
	require.NotNil(t, req.Body)
	assert.Equal(t, "lamp", req.Body.Name)
	require.NotNil(t, params.DryRun)
	assert.True(t, *params.DryRun)
}
