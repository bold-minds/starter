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

	"github.com/bold-minds/starter/internal"
)

func main() {
	os.Exit(run(context.Background(), os.Args[1:], os.Stderr))
}

// run answers at the address its flags give until ctx is done or the program is told to stop, logging to logs; it
// returns the exit code: 0 once stopped, with every request in flight answered first, 1 when it can't start or
// answer, 2 for flags it doesn't take.
func run(ctx context.Context, args []string, logs io.Writer) int {
	log := slog.New(slog.NewTextHandler(logs, nil))
	flags := flag.NewFlagSet("server", flag.ContinueOnError)
	flags.SetOutput(logs)
	addr := flags.String("addr", "127.0.0.1:8080", "the address it answers at")
	data := flags.String("data", "data", "the folder it keeps its data in, made when missing")
	if flags.Parse(args) != nil {
		return 2
	}
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()
	ln, err := start(ctx, *addr, *data)
	if err != nil {
		log.Error("cannot start", "error", err)
		return 1
	}
	log.Info("listening", "addr", ln.Addr().String())
	if err = internal.Serve(ctx, ln); err != nil {
		log.Error("stopped", "error", err)
		return 1
	}
	return 0
}

// start makes the data folder when it is missing, checks it can write there, and listens at addr.
func start(ctx context.Context, addr, data string) (net.Listener, error) {
	if err := os.MkdirAll(data, 0o750); err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}
	probe, err := os.CreateTemp(data, ".writable-*")
	if err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}
	if err = errors.Join(probe.Close(), os.Remove(probe.Name())); err != nil {
		return nil, fmt.Errorf("data folder: %w", err)
	}
	ln, err := (&net.ListenConfig{}).Listen(ctx, "tcp", addr)
	if err != nil {
		return nil, fmt.Errorf("address: %w", err)
	}
	return ln, nil
}
