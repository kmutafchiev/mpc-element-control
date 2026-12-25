// Run from the project folder: see `make lint-js`.
import js from "@eslint/js";
import globals from "globals";

// What Max's v8ui object offers to a script. "writable": the script may set it.
const max = {
  autowatch: "writable",
  inlets: "writable",
  outlets: "writable",
  outlet: "readonly",
  messagename: "readonly",
  arrayfromargs: "readonly",
  mgraphics: "readonly",
};

const rules = {
  ...js.configs.recommended.rules,
  "no-shadow": "error",
  "no-var": "error",
  "prefer-const": "error",
  "prefer-arrow-callback": "error",
  "prefer-template": "error",
  "object-shorthand": "error",
  eqeqeq: "error",
  "no-unused-vars": ["error", { args: "none" }], // Max and Node decide which arguments a function gets
};

export default [
  { linterOptions: { reportUnusedDisableDirectives: "error" } },
  {
    files: ["live-device/mpc-element-panel.js"],
    languageOptions: { ecmaVersion: 2022, sourceType: "script", globals: max }, // Max 9's modern engine
    rules,
  },
  {
    files: ["live-device/mpc-element-link.js", "tests/link_test.js"],
    languageOptions: { ecmaVersion: 2023, sourceType: "commonjs", globals: globals.node },
    rules,
  },
];
