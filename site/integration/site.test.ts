import { within } from "@testing-library/dom";
import { JSDOM } from "jsdom";
import {
  createServer,
  type IncomingMessage,
  type ServerResponse,
} from "node:http";
import type { AddressInfo } from "node:net";
import { fileURLToPath } from "node:url";
import { expect, onTestFinished, test } from "vitest";

// The site as a whole, as `astro build` made it: its own server's handler, from dist/server/entry.mjs, answering on a
// free port of 127.0.0.1 in this process. ASTRO_NODE_AUTOSTART keeps the entry from starting a server of its own.
process.env.ASTRO_NODE_AUTOSTART = "disabled";
const entry = fileURLToPath(
  new URL("../dist/server/entry.mjs", import.meta.url),
);
// eslint-disable-next-line @typescript-eslint/no-unsafe-type-assertion -- the built entry has no types; this is its handler's
const { handler } = (await import(/* @vite-ignore */ entry)) as {
  handler: (req: IncomingMessage, res: ServerResponse) => void;
};

// Starts the built site on a free port and gives its address; it stops when the test ends.
const serve = async (): Promise<string> => {
  const server = createServer(handler);
  await new Promise<void>((listening) => {
    server.listen(0, "127.0.0.1", listening);
  });
  onTestFinished(() => {
    server.close();
  });
  // eslint-disable-next-line @typescript-eslint/no-unsafe-type-assertion -- a server listening on a port has an AddressInfo
  const { port } = server.address() as AddressInfo;
  return `http://127.0.0.1:${String(port)}`;
};

// Reads an answer's HTML: its title and its first heading.
const page = async (
  res: Response,
): Promise<{ title: string; heading: string | null }> => {
  const { document } = new JSDOM(await res.text()).window;
  const heading = within(document.body).getByRole("heading", { level: 1 });
  return { title: document.title, heading: heading.textContent };
};

test.each([{ path: "/", title: "site", heading: "site" }])(
  "the built site renders $path",
  async ({ path, title, heading }) => {
    // Arrange
    const site = await serve();

    // Act
    const res = await fetch(site + path);

    // Assert
    expect([res.status, res.headers.get("content-type")]).toEqual([
      200,
      "text/html",
    ]);
    expect(await page(res)).toEqual({ title, heading });
  },
);

test.each([{ path: "/nothing" }, { path: "/nothing/below" }])(
  "the built site answers 404 for a page it doesn't have, $path",
  async ({ path }) => {
    // Arrange
    const site = await serve();

    // Act
    const res = await fetch(site + path);

    // Assert
    expect([res.status, res.headers.get("content-type")]).toEqual([
      404,
      "text/html",
    ]);
    // Astro's own 404 page: the app has none of its own
    expect(await page(res)).toEqual({
      title: "404: Not Found",
      heading: "404:  Not found",
    });
  },
);
