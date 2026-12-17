//go:build integration

// The server as a whole, through its entry point, run: started in this process on a free port with a data folder of
// its own and its real router, and stopped by its context as SIGTERM stops it. A main package's tests sit inside it:
// run is not exported, and nothing can import a main package.
package main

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

// program is a server that run started: where it answers, what stops it, and what it gives back once stopped.
type program struct {
	addr string
	stop context.CancelFunc
	code chan int    // run's exit code
	rest chan string // what run logs after its first line
}

// begin starts run on a free port of 127.0.0.1 with the flags given, and waits until it answers.
func begin(t *testing.T, args ...string) *program {
	t.Helper()
	ctx, stop := context.WithCancel(t.Context())
	t.Cleanup(stop)
	logs, logw := io.Pipe()
	p := &program{stop: stop, code: make(chan int, 1), rest: make(chan string, 1)}
	go func() {
		p.code <- run(ctx, append([]string{"-addr", "127.0.0.1:0"}, args...), logw)
		logw.Close()
	}()
	read := bufio.NewReader(logs)
	line, err := read.ReadString('\n')
	require.NoError(t, err)
	addr := listening.FindStringSubmatch(line)
	require.Len(t, addr, 2, "the first log line names no address: %q", line)
	p.addr = addr[1]
	go func() { rest, _ := io.ReadAll(read); p.rest <- string(rest) }()
	return p
}

// ask sends one request to the program and returns the answer's status and body.
func (p *program) ask(t *testing.T, method, path string) (int, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), method, "http://"+p.addr+path, nil)
	require.NoError(t, err)
	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer res.Body.Close()
	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(body)
}

func TestRun_Succeeds(t *testing.T) {
	t.Parallel()
	tests := []struct {
		name, method, path string
		status             int
		body               string
	}{
		{name: "health says it is up", method: http.MethodGet, path: "/health", status: http.StatusOK, body: "ok"},
		{name: "a path it doesn't have", method: http.MethodGet, path: "/nothing", status: http.StatusNotFound,
			body: "Not Found"},
		{name: "a method a path doesn't take", method: http.MethodPost, path: "/health",
			status: http.StatusMethodNotAllowed, body: "Method Not Allowed"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			// Arrange
			data := filepath.Join(t.TempDir(), "data")
			p := begin(t, "-data", data)

			// Act
			status, body := p.ask(t, tt.method, tt.path)

			// Assert
			assert.Equal(t, tt.status, status)
			assert.Equal(t, tt.body, body)
			assert.DirExists(t, data)
			p.stop()
			assert.Equal(t, 0, <-p.code)
			assert.Empty(t, <-p.rest)
		})
	}
}

// A request the program is in the middle of when it is told to stop gets its whole answer before run returns. The
// request asks to send its body only once the server has read its head (Expect: 100-continue), so the test knows the
// server holds it, and sends that body only after the program stopped taking new connections.
func TestRun_Succeeds_WithARequestInFlight(t *testing.T) {
	t.Parallel()

	// Arrange
	p := begin(t, "-data", t.TempDir())
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", p.addr)
	require.NoError(t, err)
	t.Cleanup(func() { conn.Close() })
	read := bufio.NewReader(conn)
	head := "POST /health HTTP/1.1\r\nHost: server\r\nContent-Length: 4\r\nExpect: 100-continue\r\n\r\n"
	_, err = io.WriteString(conn, head)
	require.NoError(t, err)
	carryOn, err := read.ReadString('\n')
	require.NoError(t, err)
	require.Equal(t, "HTTP/1.1 100 Continue\r\n", carryOn)
	_, err = read.ReadString('\n')
	require.NoError(t, err)

	// Act
	p.stop()

	// Assert
	assert.Eventually(t, func() bool {
		again, refused := (&net.Dialer{}).DialContext(t.Context(), "tcp", p.addr)
		if refused == nil {
			again.Close()
		}
		return refused != nil
	}, 5*time.Second, time.Millisecond, "the program still takes new connections")
	assert.Empty(t, p.code, "run returned with a request in flight")
	_, err = io.WriteString(conn, "body")
	require.NoError(t, err)
	res, err := http.ReadResponse(read, nil)
	require.NoError(t, err)
	defer res.Body.Close()
	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	assert.Equal(t, http.StatusMethodNotAllowed, res.StatusCode)
	assert.Equal(t, "Method Not Allowed", string(body))
	require.NoError(t, conn.SetReadDeadline(time.Now().Add(5*time.Second)))
	_, err = read.ReadByte()
	require.ErrorIs(t, err, io.EOF, "the server didn't close the connection after its last answer, as a stopping one does")
	assert.Equal(t, 0, <-p.code)
	assert.Empty(t, <-p.rest)
}

func TestRun_Fails(t *testing.T) {
	t.Parallel()
	taken, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { taken.Close() })
	folder := t.TempDir()
	file := filepath.Join(folder, "a-file")
	require.NoError(t, os.WriteFile(file, nil, 0o600))
	readOnly := filepath.Join(folder, "read-only")
	require.NoError(t, os.Mkdir(readOnly, 0o500))
	tests := []struct {
		name string
		args []string
		code int
		logs []string
	}{
		{name: "a flag it doesn't take", args: []string{"-nope"}, code: 2,
			logs: []string{"flag provided but not defined: -nope"}},
		{name: "an address that isn't one", args: []string{"-addr", "nowhere", "-data", folder}, code: 1,
			logs: []string{`msg="cannot start" error="address: listen tcp: address nowhere: missing port in address"`}},
		{name: "its address is taken", args: []string{"-addr", taken.Addr().String(), "-data", folder}, code: 1,
			logs: []string{`msg="cannot start" error="address: listen tcp `, "address already in use"}},
		{name: "its data folder is a file", args: []string{"-addr", "127.0.0.1:0", "-data", file}, code: 1,
			logs: []string{`msg="cannot start" error="data folder: mkdir `, "not a directory"}},
		{name: "a data folder it can't write", args: []string{"-addr", "127.0.0.1:0", "-data", readOnly}, code: 1,
			logs: []string{`msg="cannot start" error="data folder: open ` + readOnly + "/.writable-", "permission denied"}},
	}
	for _, tt := range tests {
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
