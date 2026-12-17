// Command second-program is one of the app's programs: it answers at -addr, keeps its data in -data, and stops on
// SIGTERM or an interrupt.
package main

import (
	"context"
	"flag"
	"io"
	"log/slog"
	"net"
	"os"
	"os/signal"
	"syscall"

	"github.com/acme/chores/internal/server"
)

func main() {
	os.Exit(run(context.Background(), os.Args[1:], os.Stderr))
}

// run answers at the address its flags give until ctx is done or the program is told to stop, logging to logs; it
// returns the exit code: 0 once stopped, 1 when it can't answer, 2 for flags it doesn't take.
func run(ctx context.Context, args []string, logs io.Writer) int {
	log := slog.New(slog.NewTextHandler(logs, nil))
	flags := flag.NewFlagSet("second-program", flag.ContinueOnError)
	flags.SetOutput(logs)
	addr := flags.String("addr", "127.0.0.1:8080", "the address it answers at")
	data := flags.String("data", "data", "the folder it keeps its data in, made when missing")
	if flags.Parse(args) != nil {
		return 2
	}
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()
	err := os.MkdirAll(*data, 0o750)
	var ln net.Listener
	if err == nil {
		ln, err = (&net.ListenConfig{}).Listen(ctx, "tcp", *addr)
	}
	if err == nil {
		log.Info("listening", "addr", ln.Addr().String())
		err = server.Serve(ctx, ln)
	}
	if err != nil {
		log.Error("stopped", "error", err)
		return 1
	}
	return 0
}
