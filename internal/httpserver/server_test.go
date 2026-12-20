package httpserver_test

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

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
	err = httpserver.Serve(ctx, listener, time.Second)

	// Assert
	assert.NoError(t, err)
}

// A stop that runs out of time with a request still unanswered fails, rather than passing for a clean stop. The
// request waits for 100 Continue before its body (Expect: 100-continue) and never sends it, so it stays open.
func Test_Serve_WithARequestStillOpen_Fails(t *testing.T) {
	t.Parallel()

	// Arrange
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)

	ctx, stop := context.WithCancel(t.Context())
	defer stop()

	served := make(chan error, 1)

	go func() { served <- httpserver.Serve(ctx, listener, 10*time.Millisecond) }()

	holdARequest(t, listener.Addr().String())

	// Act
	stop()

	// Assert
	err = <-served
	require.ErrorIs(t, err, context.DeadlineExceeded)
	assert.EqualError(t, err, "stop: context deadline exceeded")
}

// holdARequest sends the head of a POST to addr that waits for 100 Continue before its body, and returns once the
// server has said to go on. The body never comes, so the request stays open until the test ends.
func holdARequest(t *testing.T, addr string) {
	t.Helper()

	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", addr)
	require.NoError(t, err)
	t.Cleanup(func() { assert.NoError(t, conn.Close()) })

	head := "POST /health HTTP/1.1\r\nHost: server\r\nContent-Length: 4\r\nExpect: 100-continue\r\n\r\n"
	_, err = io.WriteString(conn, head)
	require.NoError(t, err)

	carryOn, err := bufio.NewReader(conn).ReadString('\n')
	require.NoError(t, err)
	require.Equal(t, "HTTP/1.1 100 Continue\r\n", carryOn)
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
	err = httpserver.Serve(t.Context(), brokenListener{listener}, time.Second)

	// Assert
	require.ErrorIs(t, err, errBroken)
	assert.EqualError(t, err, "serve: the network is down")
}
