import node from "@astrojs/node";
import svelte from "@astrojs/svelte";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "astro/config";

// The site is its own program: Astro renders on demand and the Node adapter's standalone mode starts its own server
// (`node dist/server/entry.mjs`), so no other program serves or embeds it. Svelte is for the interactive parts.
// Tailwind v4 runs as a Vite plugin; src/styles/global.css holds `@import "tailwindcss";` and the design tokens in
// `@theme`, and the layout imports it. The build bundles the server's dependencies into dist (`ssr.noExternal`), so
// the Docker image holds dist alone (Dockerfile); a dependency with a native part can't be bundled: leave it out. Only
// the build bundles them: `astro dev` fails to start with them bundled ("require is not defined").
const bundleForBuild = {
  name: "bundle-for-build",
  hooks: {
    "astro:config:setup": ({ command, updateConfig }) => {
      if (command === "build") {
        updateConfig({ vite: { ssr: { noExternal: true } } });
      }
    },
  },
};

export default defineConfig({
  output: "server",
  adapter: node({ mode: "standalone" }),
  integrations: [svelte(), bundleForBuild],
  vite: { plugins: [tailwindcss()] },
});
