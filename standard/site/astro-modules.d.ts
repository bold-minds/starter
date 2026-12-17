// Lets a TypeScript file import an .astro component (a component's own test does): typescript-eslint reads the import
// as an error type without it. `astro check` types .astro files itself.
declare module "*.astro" {
  import type { AstroComponentFactory } from "astro/runtime/server/index.js";
  const component: AstroComponentFactory;
  export default component;
}
