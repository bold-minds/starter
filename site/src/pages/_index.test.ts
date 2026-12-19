// @vitest-environment node
import { within } from "@testing-library/dom";
import { experimental_AstroContainer as AstroContainer } from "astro/container";
import { JSDOM } from "jsdom";
import { describe, expect, test } from "vitest";
import Index from "./index.astro";

describe("Index", () => {
  test.for([
    {
      name: "its title and heading name the site",
      title: "site",
      heading: "site",
    },
  ])("succeeds: $name", async ({ title, heading }) => {
    // Arrange
    const container = await AstroContainer.create();

    // Act
    const html = await container.renderToString(Index);

    // Assert
    const { document } = new JSDOM(html).window;
    expect(document.title).toBe(title);
    const found = within(document.body).getByRole("heading", { level: 1 });
    expect(found.textContent).toBe(heading);
  });
});
