// Command server is one of the app's programs: it answers at -addr, keeps its data in -data, and stops on
// SIGTERM or an interrupt.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/bold-minds/starter/internal/httpserver"
)

// The exit codes run returns.
const (
	exitStopped  = 0 // stopped when told to, with every request in flight answered first
	exitFailed   = 1 // it can't start or answer, or it stopped before answering every request in flight
	exitBadFlags = 2 // a flag it doesn't take
)

// dataFolderMode is the data folder's permissions when the program makes it.
const dataFolderMode = 0o750

// drain is how long a stop waits for the requests in flight to be answered. It is shorter than the 10 seconds that
// `docker stop` waits by default before its SIGKILL, so a stop that runs out of time still logs why and exits 1.
const drain = 8 * time.Second

func main() {
	os.Exit(run(context.Background(), os.Args[1:], os.Stderr))
}

// run answers at the address its flags give until ctx is done or the program is told to stop, logging to logs, and
// returns one of the exit codes above.
func run(ctx context.Context, args []string, logs io.Writer) int {
	log := slog.New(slog.NewTextHandler(logs, nil))
	flags := flag.NewFlagSet("server", flag.ContinueOnError)
	flags.SetOutput(logs)
	addr := flags.String("addr", "127.0.0.1:8080", "the address it answers at")
	data := flags.String("data", "data", "the folder it keeps its data in, made when missing")

	if flags.Parse(args) != nil {
		return exitBadFlags
	}

	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	listener, err := start(ctx, *addr, *data)
	if err != nil {
		log.Error("cannot start", "error", err)

		return exitFailed
	}

	log.Info("listening", "addr", listener.Addr().String())

	err = httpserver.Serve(ctx, listener, drain)
	if err != nil {
		log.Error("stopped", "error", err)

		return exitFailed
	}

	return exitStopped
}

// start makes the data folder when it is missing, checks it can write there, and listens at addr.
func start(ctx context.Context, addr, data string) (net.Listener, error) {
	err := os.MkdirAll(data, dataFolderMode)
	if err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}

	probe, err := os.CreateTemp(data, ".writable-*")
	if err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}

	err = errors.Join(probe.Close(), os.Remove(probe.Name()))
	if err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}

	listener, err := (&net.ListenConfig{}).Listen(ctx, "tcp", addr)
	if err != nil {
		return nil, fmt.Errorf("address: %w", err)
	}

	return listener, nil
}
