// Read by the Svelte integration, svelte-check and eslint alike, so all of them compile the components the same way.
// Runes mode is on for every component: legacy syntax (export let, $:) is a compile error rather than a quiet
// fallback.
export default {
  compilerOptions: { runes: true },
};
