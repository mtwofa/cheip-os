#!/usr/bin/env node
// Put BootShim (as cheipshim.efi) and lk1st on EFIESP and add a boot menu
// entry for the UEFI direct path. Experimental alternative to the normal
// chain. See UEFI-DIRECT.md.
//
//   node install-uefi-direct.mjs <EFIESP path> [BootShim.efi] [windows|cheip]
//
// default is "windows" (default) or "cheip".
// BootShim.efi defaults to boot/BootShim.efi next to this script; its sibling
// emmc_appsboot.mbn (lk1st) is copied to the EFIESP root.
//
// <EFIESP path> is the mounted EFIESP partition, or the EFIESP folder inside
// the MainOS drive. The phone must be in Mass Storage mode.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseHive, writeHive, bcdAddCheip, bcdEntries } from "../../site/bcd.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const SHIM_NAME = "cheipshim.efi";
const MENU_PATH = "\\Windows\\System32\\Boot\\" + SHIM_NAME;
const TITLE = "Cheip OS (UEFI direct)";
const MENU_TIMEOUT = 5; // seconds the boot manager waits in the menu

function usage() {
  console.error("usage: node install-uefi-direct.mjs <EFIESP path> [BootShim.efi] [windows|cheip]");
  process.exit(2);
}

const args = process.argv.slice(2);
if (args.length < 1 || args.length > 3) usage();
const [espArg] = args;
let shimArg = path.resolve(__dirname, "boot", "BootShim.efi");
let defaultArg = "windows";
const rest = args.slice(1);
const last = rest.length ? rest[rest.length - 1].toLowerCase() : "";
if (last === "windows" || last === "cheip") {
  defaultArg = last;
  rest.pop();
}
if (rest.length > 1) usage();
if (rest.length) shimArg = path.resolve(rest[0]);
const defaultChoice = defaultArg;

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
if (!fs.existsSync(shimArg)) {
  console.error(`error: BootShim file not found: ${shimArg}`);
  process.exit(1);
}

// Windows Boot Manager checks the signature of a boot application. With
// testsigning + nointegritychecks it runs test-signed binaries such as
// BootShim.efi (Microsoft OEM Test Cert 2017, TEST ONLY). An unsigned file is
// rejected with the blue :( screen, so require an Authenticode signature.
function checkSignedEfi(file, name) {
  if (file.length < 0x40 || file[0] !== 0x4d || file[1] !== 0x5a) {
    throw new Error(`${name} does not start with MZ, so it is not an EFI application`);
  }
  const pe = file.readUInt32LE(0x3c);
  if (pe + 24 + 96 > file.length || file.toString("latin1", pe, pe + 4) !== "PE\0\0") {
    throw new Error(`${name} has no PE header`);
  }
  const opt = pe + 24;
  if (file.readUInt16LE(opt) !== 0x10b) {
    throw new Error(`${name} is not a PE32 (ARM32) EFI application`);
  }
  const numDirs = file.readUInt32LE(opt + 92);
  const dd = opt + 96 + 4 * 8; // data directory 4: certificate table
  if (numDirs < 5 || dd + 8 > file.length) {
    throw new Error(`${name} has no Authenticode signature; Windows Boot Manager rejects unsigned boot applications`);
  }
  const rva = file.readUInt32LE(dd);
  const size = file.readUInt32LE(dd + 4);
  if (!rva || !size) {
    throw new Error(`${name} has no Authenticode signature; Windows Boot Manager rejects unsigned boot applications`);
  }
  return size;
}

const shim = fs.readFileSync(shimArg);
let sigSize;
try {
  sigSize = checkSignedEfi(shim, shimArg);
} catch (e) {
  console.error(`error: ${e.message}`);
  process.exit(1);
}

// BootShim is an ELF loader: it needs emmc_appsboot.mbn (lk1st, ELF32 ARM)
// at the EFIESP root. Take it from next to BootShim.efi, or keep the one
// that is already on EFIESP.
const lkBeside = path.join(path.dirname(shimArg), "emmc_appsboot.mbn");
const lkTarget = path.join(esp, "emmc_appsboot.mbn");
let lk = null;
let lkFrom = null;
if (fs.existsSync(lkBeside)) {
  lk = fs.readFileSync(lkBeside);
  lkFrom = lkBeside;
} else if (fs.existsSync(lkTarget)) {
  lk = fs.readFileSync(lkTarget);
  lkFrom = lkTarget;
} else {
  console.error("error: emmc_appsboot.mbn (lk1st) not found next to BootShim.efi or on EFIESP;");
  console.error("       BootShim cannot start without it. Put it next to BootShim.efi and run again.");
  process.exit(1);
}
if (lk.length < 20 || lk[0] !== 0x7f || lk[1] !== 0x45 || lk[2] !== 0x4c || lk[3] !== 0x46 ||
    lk[4] !== 1 || lk.readUInt16LE(18) !== 40) {
  console.error("error: emmc_appsboot.mbn is not an ELF32 ARM file; BootShim needs the lk1st ELF");
  process.exit(1);
}

// Own backup name: the installer writes BCD.cheipbak, and this entry must
// not be mixed with that one. Never touch the real BCD without a copy.
const backup = path.join(bootDir, "BCD.cheipdirbak");
if (!fs.existsSync(backup)) {
  fs.copyFileSync(bcdFile, backup);
  console.log("backup written: BCD.cheipdirbak");
} else {
  console.log("backup already exists: BCD.cheipdirbak (left untouched)");
}

fs.writeFileSync(path.join(sysBoot, SHIM_NAME), shim);
console.log(`wrote ${path.join(sysBoot, SHIM_NAME)} (${shim.length} bytes, Authenticode signature ${sigSize} bytes)`);
if (lkFrom !== lkTarget) {
  fs.writeFileSync(lkTarget, lk);
  console.log(`wrote ${lkTarget} (${lk.length} bytes)`);
} else {
  console.log(`kept ${lkTarget} (${lk.length} bytes)`);
}

const makeDefault = defaultChoice === "cheip";
let hive, id, out;
try {
  const original = fs.readFileSync(bcdFile);
  hive = parseHive(original);
  // bcdAddCheip sets the boot manager menu policy too:
  // displaybootmenu (26000020) = 1 and timeout (25000004) = MENU_TIMEOUT.
  id = bcdAddCheip(hive, { path: MENU_PATH, title: TITLE, timeout: MENU_TIMEOUT, makeDefault });
  out = writeHive(hive);
  const check = parseHive(out); // check the new hive before it replaces the real one
  bcdEntries(check); // and make sure the result is still a BCD store
} catch (e) {
  console.error(`error: cannot edit the boot menu: ${e.message || e}`);
  console.error("The BCD file was not changed.");
  process.exit(1);
}
fs.writeFileSync(bcdFile, out);

console.log(`boot menu entry added: ${TITLE} (${id}) -> ${MENU_PATH}`);
console.log(`testsigning + nointegritychecks set on the entry and boot manager.`);
console.log(`boot manager menu policy: displaybootmenu on, timeout ${MENU_TIMEOUT}s.`);
console.log(`starts by default: ${makeDefault ? TITLE : "Windows Phone"}`);
for (const e of bcdEntries(hive)) if (e.desc) console.log(`  ${e.desc} -> ${e.path}`);

console.log(`\nNext:
  1. Remove the phone safely, then restart it (Power + Volume down).
  2. Pick "${TITLE}" in the boot menu (or let the timeout start it).
  3. The rootfs image must be at C:\\Data\\Linux\\nokia-phi.img on the Data partition.
     BootShim starts emmc_appsboot.mbn (lk1st) from the EFIESP root; lk1st starts
     the kernel from extlinux.

To undo:
  1. Copy ${path.join(bootDir, "BCD.cheipdirbak")} over BCD.
  2. Delete ${path.join(sysBoot, SHIM_NAME)}.
  3. Delete cheipdir.efi next to it if an older run of this script wrote it.
  4. If the normal installer also uses ${lkTarget}, keep it; remove it only when
     the normal Cheip OS chain is not installed.
  5. If the normal installer ran after this script, its BCD.cheipbak has the
     test entry but BCD.cheipdirbak has no normal Cheip OS entry: run the
     installer boot menu step again after the copy.
     BCD.cheipbak is not touched by this script.
`);
