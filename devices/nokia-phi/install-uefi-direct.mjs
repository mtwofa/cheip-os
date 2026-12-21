#!/usr/bin/env node
// Put the UEFI direct boot kernel on EFIESP and add a boot menu entry.
// Experimental alternative to BootShim + lk1st + extlinux. See UEFI-DIRECT.md.
//
//   node install-uefi-direct.mjs <EFIESP path> <zImage-nokia-phi-dtb>
//
// <EFIESP path> is the mounted EFIESP partition, or the EFIESP folder inside
// the MainOS drive. The phone must be in Mass Storage mode.
import fs from "node:fs";
import path from "node:path";
import { parseHive, writeHive, bcdAddCheip, bcdEntries } from "../../site/bcd.mjs";

const KERNEL_NAME = "cheipdir.efi";
const MENU_PATH = "\\Windows\\System32\\Boot\\" + KERNEL_NAME;
const TITLE = "Cheip OS (UEFI direct)";

const [espArg, kernelArg] = process.argv.slice(2);
if (!espArg || !kernelArg) {
  console.error("usage: node install-uefi-direct.mjs <EFIESP path> <zImage-nokia-phi-dtb>");
  process.exit(2);
}

// Step into EFIESP when the user picked MainOS.
let esp = espArg;
if (fs.existsSync(path.join(esp, "EFIESP", "efi"))) esp = path.join(esp, "EFIESP");

const bootDir = path.join(esp, "efi", "Microsoft", "Boot");
const sysBoot = path.join(esp, "Windows", "System32", "Boot");
const bcdFile = path.join(bootDir, "BCD");
if (!fs.existsSync(bcdFile) || !fs.existsSync(sysBoot)) {
  console.error(`error: ${esp} is not EFIESP (efi\\Microsoft\\Boot\\BCD is missing)`);
  process.exit(1);
}
if (!fs.existsSync(kernelArg)) {
  console.error(`error: kernel file not found: ${kernelArg}`);
  process.exit(1);
}

const file = fs.readFileSync(kernelArg);
if (file.length < 2 || file[0] !== 0x4d || file[1] !== 0x5a) {
  console.error(`error: ${kernelArg} does not start with MZ, so it has no EFI stub`);
  process.exit(1);
}

// Own backup name: the installer writes BCD.cheipbak, and this entry must
// not be mixed with that one. Never touch the real BCD without a copy.
const backup = path.join(bootDir, "BCD.cheipdirbak");
if (!fs.existsSync(backup)) fs.copyFileSync(bcdFile, backup);

fs.writeFileSync(path.join(sysBoot, KERNEL_NAME), file);
console.log(`wrote ${path.join(sysBoot, KERNEL_NAME)} (${file.length} bytes)`);

let hive, id, out;
try {
  const original = fs.readFileSync(bcdFile);
  hive = parseHive(original);
  id = bcdAddCheip(hive, { path: MENU_PATH, title: TITLE, makeDefault: false });
  out = writeHive(hive);
  parseHive(out); // check the new hive before it replaces the real one
} catch (e) {
  console.error(`error: cannot edit the boot menu: ${e.message || e}`);
  console.error("The BCD file was not changed.");
  process.exit(1);
}
fs.writeFileSync(bcdFile, out);

console.log(`boot menu entry added: ${TITLE} (${id})`);
for (const e of bcdEntries(hive)) if (e.desc) console.log(`  ${e.desc} -> ${e.path}`);

console.log(`
Next:
  1. Remove the phone safely, then restart it (Power + Volume down).
  2. Pick "${TITLE}" in the boot menu.
  3. To undo: delete ${path.join(sysBoot, KERNEL_NAME)}, then copy
     ${path.join(bootDir, "BCD.cheipdirbak")} over BCD.
     If the installer ran after this script, that backup has no normal Cheip OS
     entry: run the installer boot menu step again after the copy.
`);
