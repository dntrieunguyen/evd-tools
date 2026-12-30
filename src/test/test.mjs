// Tests the built plugin server on made-up images. Run "npm run build" first.
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const dir = mkdtempSync(join(tmpdir(), "screenshot-test-"));
const here = (p) => fileURLToPath(new URL(p, import.meta.url));
execFileSync("powershell.exe", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", here("fixture.ps1"), "-Dir", dir]);

const client = new Client({ name: "test", version: "1.0.0" });
await client.connect(
  new StdioClientTransport({
    command: "node",
    args: [here("../../plugins/screenshot/server/server.mjs")],
    env: { ...process.env, SCREENSHOT_DIR: dir },
  }),
);

let failed = 0;
let n = 0;
async function check(title, tool, args, expected) {
  // Each case gets its own copy, since results are saved next to the source.
  if (args.file && existsSync(join(dir, args.file))) {
    const copy = `case${++n}.png`;
    copyFileSync(join(dir, args.file), join(dir, copy));
    args = { ...args, file: copy };
  }
  const r = await client.callTool({ name: tool, arguments: args });
  const text = (r.isError ? "ERROR " : "") + r.content[0].text;
  const ok = expected.test(text) && (r.isError || tool === "list_windows" || r.content.some((c) => c.type === "image"));
  if (!ok) failed++;
  console.log(`${ok ? "ok  " : "FAIL"} ${title}${ok ? "" : `\n     expected ${expected}, got: ${text}`}`);
}

const grid = "grid.png";
const box = (b) => ({ file: grid, boxes: [b] });
const crop = "crop_screenshot";
await check("finds the result panel", crop, { file: grid }, /^Saved[^]*Grid: 8 complete rows, 3 columns visible$/m);
await check("empty result", crop, { file: "empty.png" }, /Grid: 0 complete rows, 3 columns/);
await check("status bar", crop, { file: grid, with_status: true }, /^(?![^]*Status bar not found)Saved/);
await check("marks a cell", crop, box({ row: 4, column: 3, label: "OK" }), /With boxes/);
await check("marks a whole column", crop, box({ column: 3, label: "Expected: 40 in every row" }), /With boxes/);
await check("marks by pixels", "highlight_screenshot", box({ x: 10, y: 10, width: 80, height: 40 }), /With boxes/);
await check("refuses a missing row", crop, box({ row: 9, column: 1 }), /^ERROR No such cell: .*rows 1-8 and columns 1-3/);
await check("refuses rows of a scrolled grid", crop, { file: "scrolled.png", boxes: [{ row: 2, column: 1 }] }, /^ERROR The grid is scrolled/);
await check("refuses labels not in English", crop, box({ row: 1, column: 1, label: "Kết quả" }), /^ERROR [^]*English/);
await check("reports a picture without a grid", crop, { file: "plain.png" }, /^ERROR No DBeaver result grid/);
await check("stays inside its folder", crop, { file: "C:\\Windows\\none.png" }, /^ERROR No screenshot named none\.png/);
await check("reports an unknown window", "screenshot_window", { query: "no-such-window-zzz" }, /^ERROR No open window matches/);
await check("lists windows", "list_windows", {}, /^\d+: /);

await client.close();
rmSync(dir, { recursive: true, force: true });
console.log(failed ? `${failed} failed` : "All passed");
process.exitCode = failed ? 1 : 0;
