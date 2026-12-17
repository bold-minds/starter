// @vitest-environment node
import { within } from "@testing-library/dom";
import { experimental_AstroContainer as AstroContainer } from "astro/container";
import { JSDOM } from "jsdom";
import { expect, test } from "vitest";
import Index from "../../src/pages/index.astro";

test("the first page is titled with the site's name and says it", async () => {
  // Arrange
  const container = await AstroContainer.create();

  // Act
  const html = await container.renderToString(Index);

  // Assert
  const { document } = new JSDOM(html).window;
  expect(document.title).toBe("__SITE__");
  const heading = within(document.body).getByRole("heading", { level: 1 });
  expect(heading.textContent).toBe("__SITE__");
});
