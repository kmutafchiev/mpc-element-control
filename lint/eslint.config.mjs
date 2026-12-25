// Run from the project folder: see `make lint-js`.
import js from "@eslint/js";
import globals from "globals";

// What Max's jsui object offers to a script. "writable": the script may set it.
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
  "no-unused-vars": ["error", { args: "none" }], // Max and Node decide which arguments a function gets
};

export default [
  { linterOptions: { reportUnusedDisableDirectives: "error" } },
  {
    // Runs in Max's older JavaScript, where newer syntax fails only once Live loads the device.
    files: ["live-device/mpc-element-panel.js"],
    languageOptions: { ecmaVersion: 5, sourceType: "script", globals: max },
    rules,
  },
  {
    files: ["live-device/mpc-element-link.js", "tests/link_test.js"],
    languageOptions: { ecmaVersion: 2023, sourceType: "commonjs", globals: globals.node },
    rules,
  },
];
