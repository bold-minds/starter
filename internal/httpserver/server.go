// Package httpserver is the server program's HTTP server: GET /health says it is up.
package httpserver

import (
	"context"
	"fmt"
	"net"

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

// Serve answers on listener until ctx is done, then stops.
func Serve(ctx context.Context, listener net.Listener) error {
	cfg := fiber.ListenConfig{GracefulContext: ctx, DisableStartupMessage: true}

	err := New().Listener(listener, cfg)
	if err != nil {
		return fmt.Errorf("serve: %w", err)
	}

	return nil
}
