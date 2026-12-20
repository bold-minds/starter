package hold_test

import (
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/bold-minds/starter/internal/hold"
)

// The request is held until its body is sent on the connection Request returns, and then the server answers it.
func Test_Request_Succeeds(t *testing.T) {
	t.Parallel()

	// Arrange: a server that answers with the body it read, which it asks for with 100 Continue
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		assert.NoError(t, err)

		_, err = w.Write(body)
		assert.NoError(t, err)
	}))
	t.Cleanup(server.Close)

	// Act
	conn, read := hold.Request(t, server.Listener.Addr().String())

	// Assert
	_, err := io.WriteString(conn, "body")
	require.NoError(t, err)

	res, err := http.ReadResponse(read, nil)
	require.NoError(t, err)

	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	require.NoError(t, res.Body.Close())
	assert.Equal(t, http.StatusOK, res.StatusCode)
	assert.Equal(t, "body", string(body))
}
