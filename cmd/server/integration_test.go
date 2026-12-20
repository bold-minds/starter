//go:build integration

package main

// The server as a whole, through its entry point, run: started in this process on a free port with a data folder of
// its own and its real router, and stopped by its context as SIGTERM stops it. A main package's tests sit inside it:
// run is not exported, and nothing can import a main package.

import (
	"bufio"
	"context"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// listening is the line run logs first once it answers, naming where.
var listening = regexp.MustCompile(`^time=\S+ level=INFO msg=listening addr=(127\.0\.0\.1:\d+)\n$`)

// program is a server that run started: what stops it, what it gives back once stopped, and where it answers.
type program struct {
	stop context.CancelFunc
	code chan int    // run's exit code
	rest chan string // what run logs after its first line
	addr string
}

// begin starts run on a free port of 127.0.0.1 with the flags given, and waits until it answers.
func begin(t *testing.T, args ...string) *program {
	t.Helper()

	ctx, stop := context.WithCancel(t.Context())
	t.Cleanup(stop)

	logs := make(logLines, logLinesKept)
	code := make(chan int, 1)

	go func() {
		code <- run(ctx, append([]string{"-addr", "127.0.0.1:0"}, args...), logs)

		close(logs)
	}()

	line := <-logs
	addr := listening.FindStringSubmatch(line)
	require.Len(t, addr, 2, "the first log line names no address: %q", line)

	rest := make(chan string, 1)

	go func() {
		var after []string
		for line := range logs {
			after = append(after, line)
		}

		rest <- strings.Join(after, "")
	}()

	return &program{stop: stop, code: code, rest: rest, addr: addr[1]}
}

// logLines is the log that run writes to in a test. Each line run logs goes into the channel, where the test reads
// it. slog writes one whole line each time it calls Write.
type logLines chan string

// logLinesKept is how many lines run can log before the test reads them.
const logLinesKept = 64

// Write puts the line into the channel for the test to read.
func (l logLines) Write(line []byte) (int, error) {
	l <- string(line)

	return len(line), nil
}

// ask sends one request to the program and returns the answer's status and body.
func (p *program) ask(t *testing.T, method, path string) (int, string) {
	t.Helper()

	req, err := http.NewRequestWithContext(t.Context(), method, "http://"+p.addr+path, nil)
	require.NoError(t, err)

	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)

	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	require.NoError(t, res.Body.Close())

	return res.StatusCode, string(body)
}

func Test_Run_Succeeds(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name, method, path, body string
		status                   int
	}{
		{name: "health says it is up", method: http.MethodGet, path: "/health", status: http.StatusOK, body: "ok"},
		{
			name: "a path it doesn't have", method: http.MethodGet, path: "/nothing", status: http.StatusNotFound,
			body: "Not Found",
		},
		{
			name: "a method a path doesn't take", method: http.MethodPost, path: "/health",
			status: http.StatusMethodNotAllowed, body: "Method Not Allowed",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			// Arrange
			data := filepath.Join(t.TempDir(), "data")
			server := begin(t, "-data", data)

			// Act
			status, body := server.ask(t, tt.method, tt.path)

			// Assert
			assert.Equal(t, tt.status, status)
			assert.Equal(t, tt.body, body)
			assert.DirExists(t, data)
			server.stop()
			assert.Equal(t, exitStopped, <-server.code)
			assert.Empty(t, <-server.rest)
		})
	}
}

// A request the program is in the middle of when it is told to stop gets its whole answer before run returns. The
// request asks to send its body only once the server has read its head (Expect: 100-continue), so the test knows the
// server holds it, and sends that body only after the program stopped taking new connections.
func Test_Run_WithARequestInFlight_Succeeds(t *testing.T) {
	t.Parallel()

	// Arrange
	server := begin(t, "-data", t.TempDir())
	conn, read := holdARequest(t, server.addr)

	// Act
	server.stop()

	// Assert
	assert.Eventually(t, func() bool {
		again, refused := (&net.Dialer{}).DialContext(t.Context(), "tcp", server.addr)
		if refused != nil {
			return true
		}

		assert.NoError(t, again.Close())

		return false
	}, 5*time.Second, time.Millisecond, "the program still takes new connections")
	assert.Empty(t, server.code, "run returned with a request in flight")

	_, err := io.WriteString(conn, "body")
	require.NoError(t, err)

	res, err := http.ReadResponse(read, nil)
	require.NoError(t, err)

	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	require.NoError(t, res.Body.Close())
	assert.Equal(t, http.StatusMethodNotAllowed, res.StatusCode)
	assert.Equal(t, "Method Not Allowed", string(body))
	require.NoError(t, conn.SetReadDeadline(time.Now().Add(5*time.Second)))

	_, err = read.ReadByte()
	require.ErrorIs(t, err, io.EOF,
		"the server didn't close the connection after its last answer, as a stopping one does")
	assert.Equal(t, exitStopped, <-server.code)
	assert.Empty(t, <-server.rest)
}

// holdARequest sends the head of a POST to addr that waits for 100 Continue before its 4-byte body, and returns once
// the server has said to go on: the connection, and a reader for what the server sends next.
func holdARequest(t *testing.T, addr string) (net.Conn, *bufio.Reader) {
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

// takenAddress listens on a free port of 127.0.0.1 until the test ends, and returns its address.
func takenAddress(t *testing.T) string {
	t.Helper()

	taken, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { assert.NoError(t, taken.Close()) })

	return taken.Addr().String()
}

// failedStart is one way run fails to start: the flags it is given, what its logs say and the code it returns.
type failedStart struct {
	name string
	args []string
	logs []string
	code int
}

// failedStarts are the ways run fails to start, each with the folder, file or taken address it needs.
func failedStarts(t *testing.T) []failedStart {
	t.Helper()

	folder := t.TempDir()
	file := filepath.Join(folder, "a-file")
	require.NoError(t, os.WriteFile(file, nil, 0o600))

	return []failedStart{
		{
			name: "a flag it doesn't take", args: []string{"-nope"}, code: exitBadFlags,
			logs: []string{"flag provided but not defined: -nope"},
		},
		{
			name: "an address that isn't one", args: []string{"-addr", "nowhere", "-data", folder}, code: exitFailed,
			logs: []string{`msg="cannot start" error="address: listen tcp: address nowhere: missing port in address"`},
		},
		{
			name: "its address is taken", args: []string{"-addr", takenAddress(t), "-data", folder}, code: exitFailed,
			logs: []string{`msg="cannot start" error="address: listen tcp `, "address already in use"},
		},
		{
			name: "its data folder is a file", args: []string{"-addr", "127.0.0.1:0", "-data", file}, code: exitFailed,
			logs: []string{`msg="cannot start" error="data folder: mkdir `, "not a directory"},
		},
	}
}

func Test_Run_Fails(t *testing.T) {
	t.Parallel()

	for _, tt := range failedStarts(t) {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			// Arrange: a program that starts anyway stops after a while, so the test fails rather than hangs
			var logs strings.Builder

			ctx, stop := context.WithTimeout(t.Context(), 5*time.Second)
			defer stop()

			// Act
			code := run(ctx, tt.args, &logs)

			// Assert
			assert.Equal(t, tt.code, code)

			for _, want := range tt.logs {
				assert.Contains(t, logs.String(), want)
			}
		})
	}
}

// Root writes to a folder whatever its mode, so as root, the usual user in a container, no folder is one it can't
// write, and the test is skipped.
func Test_Run_WithADataFolderItCantWrite_Fails(t *testing.T) {
	t.Parallel()

	if os.Geteuid() == 0 {
		t.Skip("root can write to a folder of mode 0500")
	}

	// Arrange: a program that starts anyway stops after a while, so the test fails rather than hangs
	readOnly := filepath.Join(t.TempDir(), "read-only")
	require.NoError(t, os.Mkdir(readOnly, 0o500))

	var logs strings.Builder

	ctx, stop := context.WithTimeout(t.Context(), 5*time.Second)
	defer stop()

	// Act
	code := run(ctx, []string{"-addr", "127.0.0.1:0", "-data", readOnly}, &logs)

	// Assert
	assert.Equal(t, exitFailed, code)
	assert.Contains(t, logs.String(), `msg="cannot start" error="data folder: open `+readOnly+"/.writable-")
	assert.Contains(t, logs.String(), "permission denied")
}
