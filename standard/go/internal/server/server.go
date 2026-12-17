// Package server answers a program's HTTP calls: GET /health says it is up.
package server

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

// Serve answers on ln until ctx is done, then stops.
func Serve(ctx context.Context, ln net.Listener) error {
	cfg := fiber.ListenConfig{GracefulContext: ctx, DisableStartupMessage: true}
	if err := New().Listener(ln, cfg); err != nil {
		return fmt.Errorf("serve: %w", err)
	}
	return nil
}
