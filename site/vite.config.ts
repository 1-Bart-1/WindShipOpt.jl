// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { execSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig, type Plugin } from "vite";
import { explorerPath, gridsPath, passagesDirectory } from "./data";
import { figureColours } from "./figureStyle";
import { paperInputs } from "./paperInputs";
import { paperNumbers } from "./paperNumbers";

/** Serves the run file `name` found at `path()` in development and emits it in a build, when there is one. */
function runFile(name: string, path: () => string | undefined): Plugin {
  return {
    name: `run-file-${name}`,
    configureServer(server) {
      server.middlewares.use(`/${name}`, (_request, response, next) => {
        const file = path();
        if (!file) return next();
        response.setHeader("Content-Type", "application/json");
        response.end(readFileSync(file));
      });
    },
    generateBundle() {
      const file = path();
      if (file) this.emitFile({ type: "asset", fileName: name, source: readFileSync(file) });
    },
  };
}

const passageFile = /^(passages(-[\w]+)?|winds-[\w]+)\.json$/;

/** Serves the routed passages in development and emits them in a build, when a run has them. */
function passagesData(): Plugin {
  return {
    name: "passages-data",
    configureServer(server) {
      server.middlewares.use((request, response, next) => {
        const directory = passagesDirectory();
        const name = request.url?.split("?")[0].slice(1) ?? "";
        if (!directory || !passageFile.test(name)) return next();
        response.setHeader("Content-Type", "application/json");
        response.end(readFileSync(join(directory, name)));
      });
    },
    generateBundle() {
      const directory = passagesDirectory();
      if (!directory) return;
      for (const name of readdirSync(directory).filter((file) => passageFile.test(file)))
        this.emitFile({ type: "asset", fileName: name, source: readFileSync(join(directory, name)) });
    },
  };
}

/** The commit the site is built at, or undefined outside a git checkout. */
function siteCommit(): string | undefined {
  try {
    return execSync("git rev-parse HEAD", { cwd: import.meta.dirname, stdio: ["ignore", "pipe", "ignore"] }).toString().trim();
  } catch {
    return undefined;
  }
}

export default defineConfig({
  base: "./",
  define: {
    __SITE_COMMIT__: JSON.stringify(siteCommit()), __PAPER_NUMBERS__: JSON.stringify(paperNumbers()),
    __FIGURE_COLOURS__: JSON.stringify(figureColours()),
    __PAPER_INPUTS__: JSON.stringify(paperInputs()),
  },
  build: {
    rollupOptions: {
      input: { index: join(import.meta.dirname, "index.html"), replay: join(import.meta.dirname, "replay.html") },
    },
  },
  plugins: [
    react(),
    tailwindcss(),
    runFile("explorer.json", explorerPath),
    runFile("grids.json", gridsPath),
    passagesData(),
  ],
});
