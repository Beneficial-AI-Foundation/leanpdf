// Independent page reference for the pinned JBIG2 placement inventory.
// node pdfjs-page.mjs PDFJS_DIST PDF PAGE DENOM OUT.ppm
// PAGE starts at 1, scale is 1/DENOM. Set PDFJS_PASSWORD for encrypted input.
// A successful render can still warn or produce a blank image. Report diagnostics
// to the caller, which compares individual placements and checks for placeholders.
import { readFile, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { format, stripVTControlCharacters } from "node:util";

const [dist, pdf, pageNumber, denominator, out] = process.argv.slice(2);
const warnings = [];
// PDF.js writes some worker warnings to console.log. Keep stdout JSON-only,
// including during module initialization and document destruction.
for (const key of ["log", "warn", "error", "info"]) {
  console[key] = (...args) => warnings.push(stripVTControlCharacters(format(...args)));
}

function positive(x) {
  return Number.isSafeInteger(x) && x > 0;
}

function imagePaints(page, list, ops) {
  // Match the individual XObject and stencil paints used by these source PDFs.
  // A /Mask clipped to an owner image is decoded as part of that owner.
  const names = new Map(Object.entries(ops).map(([name, code]) => [code, name]));
  const paints = [];
  for (const [index, opcode] of list.fnArray.entries()) {
    const op = names.get(opcode);
    if (!op?.startsWith("paint") || !op.includes("Image")) continue;
    if (op !== "paintImageXObject" && op !== "paintImageMaskXObject") {
      throw new Error("unreviewed image operation: " + op);
    }
    const [arg, w, h] = list.argsArray[index];
    const id = typeof arg === "string" ? arg : arg.data;
    const width = w ?? arg.width;
    const height = h ?? arg.height;
    // On a decode error PDF.js can leave the paint in the list and resolve
    // the resource to null. Check the resolved data as well as the opcode.
    const store = id.startsWith("g_") ? page.commonObjs : page.objs;
    const image = store.get(id);
    if (!image || !(image.data?.length || image.bitmap) ||
        !positive(image.width) || !positive(image.height)) {
      throw new Error("missing decoded pixels for " + id);
    }
    if (!positive(width) || !positive(height) || image.width < width || image.height < height) {
      throw new Error("invalid or undersized decoded image: " + id);
    }
    const paint = { op, width, height };
    // PDF.js uses max(owner, mask) on each axis. For example, issue391's
    // 621 x 876 owner is drawn with a 1241 x 1752 JBIG2 mask.
    if (image.width !== width || image.height !== height) {
      paint.decodedWidth = image.width;
      paint.decodedHeight = image.height;
    }
    paints.push(paint);
  }
  if (paints.length === 0) throw new Error("no image paints on page " + pageNumber);
  return paints;
}

function ppm(context, width, height) {
  const { data } = context.getImageData(0, 0, width, height);
  const rgb = Buffer.alloc(3 * width * height);
  for (let i = 0, j = 0; i < data.length; i += 4) {
    if (data[i + 3] !== 255) throw new Error("non-opaque page on white background");
    rgb[j++] = data[i];
    rgb[j++] = data[i + 1];
    rgb[j++] = data[i + 2];
  }
  return Buffer.concat([Buffer.from(`P6\n${width} ${height}\n255\n`), rgb]);
}

async function reference() {
  if (process.argv.length !== 7 || !positive(Number(pageNumber)) || !positive(Number(denominator))) {
    throw new Error("usage: node pdfjs-page.mjs PDFJS_DIST PDF PAGE DENOM OUT.ppm");
  }
  const pdfjs = await import(pathToFileURL(resolve(dist, "legacy/build/pdf.mjs")));
  const require = createRequire(resolve(dist, "package.json"));
  const canvasVersion = require("@napi-rs/canvas/package.json").version;
  const version = `PDF.js ${pdfjs.version}, Node ${process.version}, canvas ${canvasVersion}`;
  const task = pdfjs.getDocument({
    data: new Uint8Array(await readFile(pdf)),
    password: process.env.PDFJS_PASSWORD,
    stopAtErrors: true,
    isEvalSupported: false,
    useSystemFonts: false,
    wasmUrl: resolve(dist, "wasm") + "/",
    iccUrl: resolve(dist, "iccs") + "/",
    cMapUrl: resolve(dist, "cmaps") + "/",
    cMapPacked: true,
    standardFontDataUrl: resolve(dist, "standard_fonts") + "/",
  });
  try {
    const doc = await task.promise;
    const page = await doc.getPage(Number(pageNumber));
    const viewport = page.getViewport({ scale: 1 / Number(denominator) });
    const width = Math.ceil(viewport.width);
    const height = Math.ceil(viewport.height);
    const list = await page.getOperatorList();
    const { context } = doc.canvasFactory.create(width, height);
    await page.render({ canvasContext: context, viewport, background: "white" }).promise;
    const paints = imagePaints(page, list, pdfjs.OPS);
    return { version, width, height, paints, warnings, pixels: ppm(context, width, height) };
  } finally {
    await task.destroy();
  }
}

try {
  const { pixels, ...report } = await reference();
  await writeFile(out, pixels);
  process.stdout.write(JSON.stringify(report) + "\n");
} catch (error) {
  process.stderr.write(JSON.stringify({ error: String(error), warnings }) + "\n");
  process.exitCode = 1;
}
