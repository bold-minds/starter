// Package hold is for tests: it holds an HTTP request open in the middle, so a test can stop a server with a request
// in flight.
package hold

import (
	"bufio"
	"io"
	"net"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Request sends the head of a POST /health to addr that waits for 100 Continue before its 4-byte body
// (Expect: 100-continue), and returns once the server has said to go on. The server then holds the request until the
// body comes. It returns the connection, to send the body on, and a reader for what the server sends next. The
// connection closes when the test ends.
func Request(t *testing.T, addr string) (net.Conn, *bufio.Reader) {
	t.Helper()

	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", addr)
	require.NoError(t, err)
	t.Cleanup(func() { assert.NoError(t, conn.Close()) })

	head := "POST /health HTTP/1.1\r\nHost: server\r\nContent-Length: 4\r\nExpect: 100-continue\r\n\r\n"
	_, err = io.WriteString(conn, head)
	require.NoError(t, err)

	read := bufio.NewReader(conn)
	carryOn, err := read.ReadString('\n')
	require.NoError(t, err)
	require.Equal(t, "HTTP/1.1 100 Continue\r\n", carryOn)

	_, err = read.ReadString('\n')
	require.NoError(t, err)

	return conn, read
}
