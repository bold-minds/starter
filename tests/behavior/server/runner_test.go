//go:build behavior

// Package server_test runs the server's .feature files, the ones in this folder, with godog, against the app as
// Docker Compose runs it from compose.yaml: it starts no program itself. scripts/programs.sh readies up to COPIES
// copies of the app, copy <n> the Compose project "$COMPOSE_PROJECT_NAME-<n>". Each scenario takes a copy no other
// scenario is using, restarts it on empty data and finds where each of its services listens, so COPIES scenarios run
// side by side.
package server_test

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"testing"

	"github.com/cucumber/godog"
	"github.com/stretchr/testify/require"
)

// appCopy is one copy of the app: its Compose project, and each service's address, http://127.0.0.1:<port>, by the
// service's name in compose.yaml. A step finds it with copyOf(ctx).
type appCopy struct {
	project   string
	addresses map[string]string
}

// copyKey holds a scenario's copy in its context.
type copyKey struct{}

// copyOf returns the copy the scenario runs on.
func copyOf(ctx context.Context) *appCopy {
	held, _ := ctx.Value(copyKey{}).(*appCopy)
	return held
}

func TestFeatures(t *testing.T) {
	t.Parallel()
	project := os.Getenv("COMPOSE_PROJECT_NAME")
	require.NotEmpty(t, project, "no COMPOSE_PROJECT_NAME: run the tests by task or scripts/programs.sh")
	copies, err := strconv.Atoi(os.Getenv("COPIES"))
	if err != nil || copies < 1 {
		copies = 1
	}
	free := make(chan *appCopy, copies)
	for n := range copies {
		free <- &appCopy{project: fmt.Sprintf("%s-%d", project, n)}
	}
	suite := godog.TestSuite{
		ScenarioInitializer: func(sc *godog.ScenarioContext) {
			sc.Before(func(ctx context.Context, _ *godog.Scenario) (context.Context, error) {
				held := <-free
				return context.WithValue(ctx, copyKey{}, held), held.restart(ctx)
			})
			sc.After(func(ctx context.Context, _ *godog.Scenario, _ error) (context.Context, error) {
				free <- copyOf(ctx)
				return ctx, nil
			})
			steps(sc)
		},
		Options: &godog.Options{
			Format: "pretty", Paths: []string{"."}, TestingT: t, Strict: true, Concurrency: copies,
		},
	}
	require.Zero(t, suite.Run(), "a scenario failed")
}

// steps adds the steps the .feature files use, each with sc.Step.
func steps(sc *godog.ScenarioContext) {}

// restart gives the copy an empty start, its data being a tmpfs that a restart empties, and finds its addresses: a
// restart publishes each port anew. `up` starts a copy no scenario has used yet.
func (c *appCopy) restart(ctx context.Context) error {
	if _, err := c.compose(ctx, "restart", "--timeout", "1"); err != nil {
		return err
	}
	if _, err := c.compose(ctx, "up", "--wait", "--no-build", "--no-recreate"); err != nil {
		return err
	}
	out, err := c.compose(ctx, "ps", "--format", "json")
	if err != nil {
		return err
	}
	c.addresses = map[string]string{}
	lines := bufio.NewScanner(bytes.NewReader(out))
	for lines.Scan() {
		var service struct {
			Service    string
			Publishers []struct{ PublishedPort int }
		}
		if json.Unmarshal(lines.Bytes(), &service) != nil {
			return fmt.Errorf("docker compose -p %s ps gave a line that isn't JSON: %s", c.project, lines.Bytes())
		}
		for _, published := range service.Publishers {
			if published.PublishedPort != 0 {
				c.addresses[service.Service] = "http://127.0.0.1:" + strconv.Itoa(published.PublishedPort)
			}
		}
	}
	return nil
}

// compose runs one docker compose command on the copy, from the repo's root, three folders up, where compose.yaml is.
func (c *appCopy) compose(ctx context.Context, args ...string) ([]byte, error) {
	cmd := exec.CommandContext(ctx, "docker", append([]string{"compose", "-p", c.project}, args...)...)
	cmd.Dir = "../../.."
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("docker compose -p %s %v: %w: %s", c.project, args, err, stderr.Bytes())
	}
	return out, nil
}
