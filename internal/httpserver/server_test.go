package httpserver_test

import (
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/bold-minds/starter/internal/httpserver"
)

func Test_New_Succeeds(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name   string
		path   string
		body   string
		status int
	}{
		{name: "health says it is up", path: "/health", status: http.StatusOK, body: "ok"},
		{name: "an unknown path is not found", path: "/nothing-here", status: http.StatusNotFound, body: "Not Found"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			// Arrange
			req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, tt.path, nil)

			// Act
			res, err := httpserver.New().Test(req)

			// Assert
			require.NoError(t, err)

			body, err := io.ReadAll(res.Body)
			require.NoError(t, err)
			require.NoError(t, res.Body.Close())
			assert.Equal(t, tt.status, res.StatusCode)
			assert.Equal(t, tt.body, string(body))
		})
	}
}

func Test_Serve_Succeeds(t *testing.T) {
	t.Parallel()

	// Arrange
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)

	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	// Act
	err = httpserver.Serve(ctx, listener)

	// Assert
	assert.NoError(t, err)
}

// brokenListener is a listener whose every Accept fails.
type brokenListener struct{ net.Listener }

// Accept fails.
func (brokenListener) Accept() (net.Conn, error) {
	return nil, errBroken
}

var errBroken = errors.New("the network is down")

func Test_Serve_WithABrokenListener_Fails(t *testing.T) {
	t.Parallel()

	// Arrange
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { assert.NoError(t, listener.Close()) })

	// Act
	err = httpserver.Serve(t.Context(), brokenListener{listener})

	// Assert
	require.ErrorIs(t, err, errBroken)
	assert.EqualError(t, err, "serve: the network is down")
}
