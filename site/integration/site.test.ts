import { within } from "@testing-library/dom";
import { JSDOM } from "jsdom";
import {
  createServer,
  type IncomingMessage,
  type ServerResponse,
} from "node:http";
import { fileURLToPath } from "node:url";
import { expect, onTestFinished, test } from "vitest";

// The site as a whole, as `astro build` made it: its own server's handler, from dist/server/entry.mjs, answering on a
// free port of 127.0.0.1 in this process. ASTRO_NODE_AUTOSTART keeps the entry from starting a server of its own.
process.env.ASTRO_NODE_AUTOSTART = "disabled";

type Handler = (req: IncomingMessage, res: ServerResponse) => void;

const isHandler = (value: unknown): value is Handler =>
  typeof value === "function";

const entry = fileURLToPath(
  new URL("../dist/server/entry.mjs", import.meta.url),
);
const built: unknown = await import(/* @vite-ignore */ entry);
if (
  typeof built !== "object" ||
  built === null ||
  !("handler" in built) ||
  !isHandler(built.handler)
) {
  throw new Error(`${entry} has no handler: run astro build`);
}
const { handler } = built;

// The port 0 asks the system for any free one.
const anyFreePort = 0;

// Starts the built site on a free port and gives its address; it stops when the test ends.
const serve = async (): Promise<string> => {
  const server = createServer(handler);
  await new Promise<void>((listening) => {
    server.listen(anyFreePort, "127.0.0.1", listening);
  });
  onTestFinished(() => {
    server.close();
  });
  const address = server.address();
  if (address === null || typeof address === "string") {
    throw new Error(`the site listens on no port: ${String(address)}`);
  }
  return `http://127.0.0.1:${String(address.port)}`;
};

// Reads an answer's HTML: its title and its first heading.
const page = async (
  res: Response,
): Promise<{ title: string; heading: string | null }> => {
  const { document } = new JSDOM(await res.text()).window;
  const heading = within(document.body).getByRole("heading", { level: 1 });
  return { title: document.title, heading: heading.textContent };
};

test.each([{ path: "/", status: 200, title: "site", heading: "site" }])(
  "the built site renders $path",
  async ({ path, status, title, heading }) => {
    // Arrange
    const site = await serve();

    // Act
    const res = await fetch(site + path);

    // Assert
    expect([res.status, res.headers.get("content-type")]).toEqual([
      status,
      "text/html",
    ]);
    expect(await page(res)).toEqual({ title, heading });
  },
);

test.each([
  { path: "/nothing", status: 404 },
  { path: "/nothing/below", status: 404 },
])(
  "the built site answers 404 for a page it doesn't have, $path",
  async ({ path, status }) => {
    // Arrange
    const site = await serve();

    // Act
    const res = await fetch(site + path);

    // Assert
    expect([res.status, res.headers.get("content-type")]).toEqual([
      status,
      "text/html",
    ]);
    // Astro's own 404 page: the app has none of its own
    expect(await page(res)).toEqual({
      title: "404: Not Found",
      heading: "404:  Not found",
    });
  },
);
