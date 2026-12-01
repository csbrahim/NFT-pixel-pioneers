// Generates ERC-721 metadata JSON files for the Pixel Pioneers collection.
//
// Usage:
//   node scripts/generate-metadata.mjs <imagesDir> <imagesCID> [outDir]
//
// Example:
//   node scripts/generate-metadata.mjs ./images bafybeiXXXXXXXX ./metadata
//
// Expected files in <imagesDir>:
//   1.png, 2.png, ... N.png   (numbered with no gaps; .png/.jpg/.jpeg/.gif/.webp)
//   hidden.png                (the "unrevealed" image; same extensions allowed)
//
// Output in <outDir>:
//   1.json ... N.json and hidden.json   -> upload this whole folder to IPFS (Pinata)
//   baseURI        = ipfs://<metadataCID>/
//   notRevealedURI = ipfs://<metadataCID>/hidden.json

import { readdirSync, mkdirSync, writeFileSync } from "node:fs";
import { extname, basename } from "node:path";

const [, , imagesDir = "./images", imagesCid, outDir = "./metadata"] = process.argv;

if (!imagesCid) {
  console.error("Usage: node scripts/generate-metadata.mjs <imagesDir> <imagesCID> [outDir]");
  process.exit(1);
}

const EXTS = new Set([".png", ".jpg", ".jpeg", ".gif", ".webp"]);
const COLLECTION = "Pixel Pioneers";
const DESCRIPTION = "Pixel Pioneers: an ERC-721 collection on Ethereum (Sepolia testnet demo).";

const all = readdirSync(imagesDir).filter((f) => EXTS.has(extname(f).toLowerCase()));

// ── Numbered images ──────────────────────────────────────────────────────────
const numbered = all
  .filter((f) => /^\d+$/.test(basename(f, extname(f))))
  .sort((a, b) => parseInt(a, 10) - parseInt(b, 10));

if (numbered.length === 0) {
  console.error(`No numbered images (1.png, 2.png, ...) found in ${imagesDir}`);
  process.exit(1);
}

// Token IDs start at 1 in the contract: the sequence must be 1..N with no gaps.
numbered.forEach((file, i) => {
  const id = parseInt(basename(file, extname(file)), 10);
  if (id !== i + 1) {
    console.error(`Gap or duplicate in numbering: expected ${i + 1}, found ${file}`);
    process.exit(1);
  }
});

mkdirSync(outDir, { recursive: true });

for (const file of numbered) {
  const id = parseInt(basename(file, extname(file)), 10);
  const metadata = {
    name: `${COLLECTION} #${id}`,
    description: DESCRIPTION,
    image: `ipfs://${imagesCid}/${file}`,
    attributes: [],
  };
  writeFileSync(`${outDir}/${id}.json`, JSON.stringify(metadata, null, 2));
}

// ── Hidden (unrevealed) metadata ─────────────────────────────────────────────
const hiddenImage = all.find((f) => basename(f, extname(f)).toLowerCase() === "hidden");
if (hiddenImage) {
  const hidden = {
    name: `Unrevealed ${COLLECTION}`,
    description: "This Pioneer has not been revealed yet.",
    image: `ipfs://${imagesCid}/${hiddenImage}`,
    attributes: [],
  };
  writeFileSync(`${outDir}/hidden.json`, JSON.stringify(hidden, null, 2));
} else {
  console.warn("WARNING: no hidden.(png|jpg|...) found, hidden.json was NOT generated.");
}

console.log(`Generated ${numbered.length} token files${hiddenImage ? " + hidden.json" : ""} in ${outDir}`);
console.log(`MAX_SUPPLY in the contract is 1000, but you only have ${numbered.length} images.`);