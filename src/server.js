import { execFile } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "capture.ps1");
const OUT_DIR = process.env.SCREENSHOT_DIR || join(homedir(), "claude-screenshots");

function capture(request) {
  return new Promise((resolve, reject) => {
    execFile(
      "powershell.exe",
      ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", SCRIPT],
      {
        env: { ...process.env, SHOT_REQUEST: JSON.stringify(request) },
        maxBuffer: 64 * 1024 * 1024,
        timeout: 30_000,
        windowsHide: true,
      },
      (err, stdout, stderr) => {
        let result;
        try {
          result = JSON.parse(stdout);
        } catch {
          return reject(new Error(stderr.trim() || err?.message || "Capture returned no result"));
        }
        if (result.error) return reject(new Error(result.error));
        resolve(result);
      },
    );
  });
}

// Files always land in OUT_DIR and never replace an existing one.
function outputPath(name) {
  mkdirSync(OUT_DIR, { recursive: true });
  const stamp = new Date().toISOString().replace(/[:.]/g, "-");
  const base =
    (name ?? "")
      .replace(/\.png$/i, "")
      .replace(/[<>:"/\\|?*\x00-\x1f]/g, "_")
      .replace(/^[. ]+|[. ]+$/g, "")
      .slice(0, 100) || "screenshot";
  let path = join(OUT_DIR, name ? `${base}.png` : `${base}-${stamp}.png`);
  if (existsSync(path)) path = join(OUT_DIR, `${base}-${stamp}.png`);
  return path;
}

function imageResult(r) {
  const lines = [
    `Saved: ${r.path} (${r.width}x${r.height})`,
    `Image below is ${r.previewWidth}x${r.previewHeight}; its pixels are the coordinates for further calls on that file.`,
  ];
  if (r.marked) lines.push(`With boxes (shown below): ${r.marked}`);
  if (r.grid) {
    const cut = [r.grid.lastRowCut && "last row", r.grid.lastColumnCut && "last column"].filter(Boolean).join(" and ");
    lines.push(`Grid: ${r.grid.rows} complete rows, ${r.grid.columns} columns visible${cut ? ` (${cut} cut off)` : ""}${r.grid.scrolled ? "; scrolled, the first visible row is not number 1" : ""}`);
  }
  if (r.status === false) lines.push("Status bar not found, so it was left out.");
  if (r.full) lines.push(`Whole window: ${r.full.path} (${r.full.width}x${r.full.height})`);
  if (r.window) lines.push(`Window: ${r.window.title} [${r.window.process}]`);
  if (r.others?.length) {
    lines.push("Other matching windows (pass handle to pick one):");
    for (const w of r.others) lines.push(`- ${w.handle}: ${w.title} [${w.process}]${w.inFront ? " (open in front of the captured window)" : ""}`);
  }
  return {
    content: [
      { type: "text", text: lines.join("\n") },
      { type: "image", data: r.preview, mimeType: "image/png" },
    ],
  };
}

const server = new McpServer({ name: "screenshot", version: "1.0.0" });
const region = z.object({
  x: z.number().min(0).describe("Left edge"),
  y: z.number().min(0).describe("Top edge"),
  width: z.number().positive(),
  height: z.number().positive(),
});
const index = z.number().int().min(1).optional();
const boxes = z
  .array(
    z
      .object({
        row: z.number().int().min(0).optional().describe("DBeaver row number (0 = header). Omit for a whole column"),
        row_to: index.describe("Last row, to cover several"),
        column: index.describe("DBeaver grid column, counted from the left without the row numbers. Omit for a whole row"),
        column_to: index.describe("Last column, to cover several"),
        x: z.number().min(0).optional().describe("Left edge, only when not using row/column"),
        y: z.number().min(0).optional(),
        width: z.number().positive().optional(),
        height: z.number().positive().optional(),
        label: z
          .string()
          .max(80)
          .refine((t) => !/[^\p{ASCII}\P{L}]/u.test(t), "Labels must be in English: translate this text.")
          .optional()
          .describe("Short text on the box, e.g. '1' or 'Expected: 40'. Always in English, whatever language the user writes in"),
        label_position: z
          .enum(["above", "below", "left", "right", "inside"])
          .optional()
          .describe("Preferred side; the tool picks another spot if the label would hide content there"),
      })
      .refine(
        (b) =>
          b.row !== undefined || b.column !== undefined
            ? b.x === undefined && b.y === undefined && b.width === undefined && b.height === undefined
            : b.x !== undefined && b.y !== undefined && b.width !== undefined && b.height !== undefined,
        "Give either row/column, or all of x, y, width and height.",
      ),
  )
  .min(1)
  .max(20);
const withStatus = z
  .boolean()
  .optional()
  .describe("Add DBeaver's row count and run time under the result panel, when the evidence should show them");
const fileName = z.string().optional().describe("Optional file name for the PNG, without a folder");

server.registerTool(
  "list_windows",
  {
    description: "List open windows (title, process, handle), topmost first.",
    inputSchema: {},
    annotations: { readOnlyHint: true },
  },
  async () => {
    const { windows } = await capture({ action: "list" });
    const text = windows
      .map((w) => `${w.handle}: ${w.title} [${w.process}]${w.minimized ? " (minimized)" : ""}`)
      .join("\n");
    return { content: [{ type: "text", text: text || "No open windows." }] };
  },
);

server.registerTool(
  "screenshot_desktop",
  {
    description: "Capture the whole desktop or one monitor. Saves a PNG and returns the image.",
    inputSchema: {
      monitor: z.number().int().min(0).default(0).describe("0 = all monitors, 1..n = one monitor"),
      file_name: fileName,
    },
  },
  async ({ monitor, file_name }) =>
    imageResult(await capture({ action: "desktop", monitor, path: outputPath(file_name) })),
);

server.registerTool(
  "screenshot_window",
  {
    description:
      "Capture one window, even when other windows cover it. Give an app or title (e.g. 'dbeaver'), or a handle from list_windows. Saves a PNG and returns the image. For database evidence from DBeaver, set result_only: it finds the result grid itself, saves the whole window, and returns only the result panel as <name>-crop.png. Cells whose position is already known (from the expected result or an earlier look) can be marked in the same call with boxes by row and column; otherwise look first, then use highlight_screenshot on the -crop file. Check the reported row count against the expected one, and that nothing is cut off.",
    inputSchema: {
      query: z.string().min(1).optional().describe("Part of the process name or window title"),
      handle: z.number().int().optional().describe("Exact window handle from list_windows"),
      result_only: z.boolean().optional().describe("Return only the DBeaver result panel, found automatically"),
      with_status: withStatus,
      region: region
        .optional()
        .describe("For other apps: return only this area, in pixels of the image returned earlier for the whole window"),
      boxes: boxes.optional().describe("Red boxes; also saves a -marked.png and returns that image. x/y are pixels of the whole-window image"),
      file_name: fileName,
    },
  },
  async ({ query, handle, result_only, with_status, region, boxes, file_name }) => {
    if (!query && !handle) throw new Error("Give either query or handle.");
    if (result_only && region) throw new Error("Give either result_only or region.");
    if (with_status && !result_only) throw new Error("with_status needs result_only.");
    const path = outputPath(file_name);
    const cropPath = path.replace(/\.png$/i, "-crop.png");
    return imageResult(await capture({ action: "window", query, handle, resultOnly: result_only, withStatus: with_status, region, boxes, path, cropPath }));
  },
);

// Only the file name is used, so nothing outside OUT_DIR can be read or written.
function savedScreenshot(file) {
  const name = basename(file);
  const source = join(OUT_DIR, name);
  if (!/\.png$/i.test(name) || !existsSync(source)) {
    throw new Error(`No screenshot named ${name} in ${OUT_DIR}.`);
  }
  if (/-marked\.png$/i.test(name)) throw new Error("Give the original screenshot, not the marked copy.");
  return source;
}

server.registerTool(
  "crop_screenshot",
  {
    description:
      "Cut a saved screenshot down to one area at full resolution, saved as <name>-crop.png; the original is kept. For DBeaver results leave out x, y, width and height: the result panel is found automatically. If something must be marked, pass boxes in the same call; this also saves <name>-crop-marked.png and returns only that image. Check that every header, row and column needed is complete; if not, call again with the original file. To correct boxes, use highlight_screenshot on the -crop file.",
    inputSchema: {
      file: z.string().min(1).describe("Original screenshot: the saved path or its file name"),
      x: z.number().min(0).optional().describe("Left edge, in pixels of the image returned for that file"),
      y: z.number().min(0).optional().describe("Top edge"),
      width: z.number().positive().optional(),
      height: z.number().positive().optional(),
      with_status: withStatus,
      boxes: boxes.optional().describe("Red boxes, by grid row/column or in pixels of the same image as x and y (not of the crop)"),
    },
  },
  async ({ file, with_status, boxes, ...area }) => {
    const source = savedScreenshot(file);
    if (/-crop\.png$/i.test(source)) throw new Error("Give the original screenshot, not the cropped copy.");
    const given = Object.values(area).filter((v) => v !== undefined).length;
    if (given !== 0 && given !== 4) throw new Error("Give all of x, y, width and height, or none of them.");
    if (with_status && given) throw new Error("with_status works only without x, y, width and height.");
    const cropPath = source.replace(/\.png$/i, "-crop.png");
    return imageResult(
      await capture({ action: "crop", source, resultOnly: given === 0, withStatus: with_status, region: given ? area : undefined, boxes, cropPath }),
    );
  },
);

server.registerTool(
  "highlight_screenshot",
  {
    description:
      "Draw red boxes around the areas to focus on in a saved screenshot. Use whenever the user wants something circled, marked or highlighted. For cells of a DBeaver grid give row and column: the box then fits the cell exactly. For anything else give x, y, width and height. The original is kept; the result is saved as <name>-marked.png. Look at the returned image: if a box is off or hides content, call again with the same file and corrected boxes (this replaces the marked copy).",
    inputSchema: {
      file: z.string().min(1).describe("Screenshot or its -crop copy: the saved path or its file name"),
      boxes: boxes.describe("Areas by grid row/column, or in pixels of the image returned for that file, with a small margin"),
    },
  },
  async ({ file, boxes }) =>
    imageResult(await capture({ action: "highlight", source: savedScreenshot(file), boxes })),
);

await server.connect(new StdioServerTransport());
