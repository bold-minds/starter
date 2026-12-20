// Package httpserver is the server program's HTTP server: GET /health says it is up.
package httpserver

import (
	"context"
	"fmt"
	"net"
	"time"

	"github.com/gofiber/fiber/v3"
)

// New returns the program's routes.
func New() *fiber.App {
	app := fiber.New()
	app.Get("/health", func(c fiber.Ctx) error {
		return c.SendString("ok")
	})

	return app
}

// Serve answers on listener until ctx is done, then stops: it takes no new connections and waits up to drain for
// the requests in flight to be answered. A stop that runs out of time first fails.
func Serve(ctx context.Context, listener net.Listener, drain time.Duration) error {
	app := New()

	// Fiber gives the stop's error only to this hook, and Listener returns nil however the stop went. Listener
	// returns after the hook has run.
	var stopped error

	app.Hooks().OnPostShutdown(func(err error) error {
		stopped = err

		return nil
	})

	cfg := fiber.ListenConfig{GracefulContext: ctx, DisableStartupMessage: true, ShutdownTimeout: drain}

	err := app.Listener(listener, cfg)
	if err != nil {
		return fmt.Errorf("serve: %w", err)
	}

	if stopped != nil {
		return fmt.Errorf("stop: %w", stopped)
	}

	return nil
}
