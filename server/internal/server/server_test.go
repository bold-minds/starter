package server_test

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

	"github.com/bold-minds/starter/server/internal/server"
)

func TestNew_Succeeds(t *testing.T) {
	t.Parallel()
	tests := []struct {
		name   string
		path   string
		status int
		body   string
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
			res, err := server.New().Test(req)

			// Assert
			require.NoError(t, err)
			defer res.Body.Close()
			body, err := io.ReadAll(res.Body)
			require.NoError(t, err)
			assert.Equal(t, tt.status, res.StatusCode)
			assert.Equal(t, tt.body, string(body))
		})
	}
}

func TestServe_Succeeds(t *testing.T) {
	t.Parallel()

	// Arrange
	ln, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	// Act
	err = server.Serve(ctx, ln)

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

func TestServe_Fails_WithABrokenListener(t *testing.T) {
	t.Parallel()

	// Arrange
	ln, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { ln.Close() })

	// Act
	err = server.Serve(t.Context(), brokenListener{ln})

	// Assert
	require.ErrorIs(t, err, errBroken)
	assert.EqualError(t, err, "serve: the network is down")
}
