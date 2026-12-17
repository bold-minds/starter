// A main package's tests sit inside it: run is not exported, and nothing can import a main package.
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

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// health asks the program at addr whether it is up, and returns the answer's status and body.
func health(t *testing.T, addr string) (int, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, "http://"+addr+"/health", nil)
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

	// Arrange
	data := filepath.Join(t.TempDir(), "data")
	ctx, cancel := context.WithCancel(t.Context())
	logs, logw := io.Pipe()
	code := make(chan int, 1)

	// Act
	go func() { code <- run(ctx, []string{"-addr", "127.0.0.1:0", "-data", data}, logw); logw.Close() }()

	// Assert
	read := bufio.NewReader(logs)
	line, err := read.ReadString('\n')
	require.NoError(t, err)
	addr := regexp.MustCompile(`level=INFO msg=listening addr=(127\.0\.0\.1:\d+)\n$`).FindStringSubmatch(line)
	require.Len(t, addr, 2, "the first log line names no address: %q", line)
	status, body := health(t, addr[1])
	assert.Equal(t, http.StatusOK, status)
	assert.Equal(t, "ok", body)
	assert.DirExists(t, data)
	cancel()
	rest, err := io.ReadAll(read)
	require.NoError(t, err)
	assert.Empty(t, string(rest))
	assert.Equal(t, 0, <-code)
}

func TestRun_Fails(t *testing.T) {
	t.Parallel()
	taken, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { taken.Close() })
	data := t.TempDir()
	file := filepath.Join(data, "a-file")
	require.NoError(t, os.WriteFile(file, nil, 0o600))
	tests := []struct {
		name string
		args []string
		code int
		logs string
	}{
		{name: "a flag it doesn't take", args: []string{"-nope"}, code: 2, logs: "flag provided but not defined: -nope"},
		{name: "its address is taken", args: []string{"-addr", taken.Addr().String(), "-data", data}, code: 1,
			logs: "address already in use"},
		{name: "its data folder is a file", args: []string{"-addr", "127.0.0.1:0", "-data", file}, code: 1,
			logs: "not a directory"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			// Arrange
			var logs strings.Builder

			// Act
			code := run(t.Context(), tt.args, &logs)

			// Assert
			assert.Equal(t, tt.code, code)
			assert.Contains(t, logs.String(), tt.logs)
		})
	}
}
