#!/usr/bin/env node
// Repeatable installer for the normal Lumia 920 boot chain (BootShim -> lk1st).
// Usage: node install-bcd.mjs <EFIESP path> [boot files dir] [default]
//   default = "windows" (default) or "cheip"
import { readFile, writeFile, access } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseHive, writeHive, bcdAddCheip, bcdEntries } from "../../site/bcd.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_BOOT_DIR = path.resolve(__dirname, "..", "boot");

async function exists(p) { try { await access(p); return true; } catch { return false; } }

function usage() {
  console.error("Usage: node install-bcd.mjs <EFIESP path> [boot files dir] [default]");
  console.error("  default: 'windows' (default) or 'cheip'");
}

async function main() {
  const efiesp = process.argv[2];
  const bootDir = process.argv[3] ? path.resolve(process.argv[3]) : DEFAULT_BOOT_DIR;
  const defaultChoice = (process.argv[4] || "windows").toLowerCase();
  if (!efiesp) { usage(); process.exit(1); }
  if (!["windows", "cheip"].includes(defaultChoice)) { usage(); process.exit(1); }

  const root = efiesp;
  const bootDirPath = path.join(root, "efi", "Microsoft", "Boot");
  const bcdPath = path.join(bootDirPath, "BCD");
  const sysBoot = path.join(root, "Windows", "System32", "Boot");
  if (!(await exists(bcdPath)) || !(await exists(sysBoot))) {
    throw new Error(`"${root}" is not EFIESP: efi\\Microsoft\\Boot\\BCD is missing.`);
  }

  const shimPath = path.join(bootDir, "BootShim.efi");
  const lkPath = path.join(bootDir, "emmc_appsboot.mbn");
  if (!(await exists(shimPath)) || !(await exists(lkPath))) {
    throw new Error(`Boot files not found in "${bootDir}" (need BootShim.efi and emmc_appsboot.mbn).`);
  }

  const original = new Uint8Array(await readFile(bcdPath));
  const bakPath = path.join(bootDirPath, "BCD.cheipbak");
  if (!(await exists(bakPath))) {
    await writeFile(bakPath, original);
    console.log("Backup written: BCD.cheipbak");
  } else {
    console.log("Backup already exists: BCD.cheipbak (left untouched)");
  }

  await writeFile(path.join(sysBoot, "cheipshim.efi"), await readFile(shimPath));
  await writeFile(path.join(root, "emmc_appsboot.mbn"), await readFile(lkPath));
  console.log("Bootloader copied.");

  const variants = {};
  for (const first of [true, false]) {
    const h = parseHive(original);
    bcdAddCheip(h, { makeDefault: first });
    const b = writeHive(h);
    parseHive(b);
    variants[first ? "cheip" : "windows"] = b;
  }
  await writeFile(path.join(bootDirPath, "BCD.cheipos"), variants.cheip);
  await writeFile(path.join(bootDirPath, "BCD.cheipwin"), variants.windows);

  const hive = parseHive(original);
  const makeDefault = defaultChoice === "cheip";
  const id = bcdAddCheip(hive, { makeDefault });
  const bcd = writeHive(hive);
  parseHive(bcd);
  await writeFile(bcdPath, bcd);

  console.log("Boot menu ready:", bcdEntries(hive).filter((e) => e.desc).map((e) => e.desc).join(", "));
  console.log("Cheip OS entry", id, "| starts by default:", makeDefault ? "Cheip OS" : "Windows Phone");
  console.log("");
  console.log("To undo: copy BCD.cheipbak over BCD, then delete");
  console.log("  " + path.join(sysBoot, "cheipshim.efi"));
  console.log("  " + path.join(root, "emmc_appsboot.mbn"));
}

main().catch((e) => { console.error("Error:", e.message || e); process.exit(1); });
