// Bundles server.js with its libraries, so users of the plugin need no npm install.
import { build } from "esbuild";
import { copyFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const path = (p) => fileURLToPath(new URL(p, import.meta.url));
await build({
  entryPoints: [path("server.js")],
  outfile: path("../plugins/screenshot/server/server.mjs"),
  bundle: true,
  platform: "node",
  format: "esm",
  target: "node18",
  legalComments: "eof",
  banner: { js: 'import { createRequire } from "node:module"; const require = createRequire(import.meta.url);' },
});
copyFileSync(path("capture.ps1"), path("../plugins/screenshot/server/capture.ps1"));
console.log("Built plugins/screenshot/server");
