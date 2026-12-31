#!/usr/bin/env node
// Put the signed UEFI-direct loader (cheipldr.efi) and the EFI-stub kernel
// (zImage-nokia-phi-dtb, installed as cheipdir.efi) on EFIESP and add a boot
// menu entry for the UEFI direct path. Experimental alternative to the normal
// BootShim -> lk1st -> extlinux chain. See UEFI-DIRECT.md.
//
//   node install-uefi-direct.mjs <EFIESP path> [loader.efi] [zImage-nokia-phi-dtb] [windows|cheip]
//
// loader.efi defaults to boot/cheipldr.efi next to this script.
// zImage-nokia-phi-dtb defaults to boot/zImage-nokia-phi-dtb next to this
// script, then to zImage-nokia-phi-dtb two folders above (the artifact root).
// The last argument is "windows" (default) or "cheip" (default boot entry).
//
// <EFIESP path> is the mounted EFIESP partition, or the EFIESP folder inside
// the MainOS drive. The phone must be in Mass Storage mode.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseHive, writeHive, bcdAddCheip, bcdEntries } from "../../site/bcd.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const LOADER_NAME = "cheipldr.efi";
const KERNEL_NAME = "cheipdir.efi";
const MENU_PATH = "\\Windows\\System32\\Boot\\" + LOADER_NAME;
const KERNEL_PATH = "\\Windows\\System32\\Boot\\" + KERNEL_NAME;
const TITLE = "Cheip OS (UEFI direct)";
const MENU_TIMEOUT = 5; // seconds the boot manager waits in the menu

function usage() {
  console.error("usage: node install-uefi-direct.mjs <EFIESP path> [loader.efi] [zImage-nokia-phi-dtb] [windows|cheip]");
  process.exit(2);
}

const args = process.argv.slice(2);
if (args.length < 1 || args.length > 4) usage();
const [espArg] = args;
const rest = args.slice(1);
let defaultArg = "windows";
const last = rest.length ? rest[rest.length - 1].toLowerCase() : "";
if (last === "windows" || last === "cheip") {
  defaultArg = last;
  rest.pop();
}
if (rest.length > 2) usage();
const loaderArg = path.resolve(rest[0] || path.resolve(__dirname, "boot", LOADER_NAME));
let kernelArg;
if (rest[1]) {
  kernelArg = path.resolve(rest[1]);
} else {
  const inBoot = path.resolve(__dirname, "boot", "zImage-nokia-phi-dtb");
  const inRoot = path.resolve(__dirname, "..", "..", "zImage-nokia-phi-dtb");
  kernelArg = fs.existsSync(inBoot) ? inBoot : inRoot;
}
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
if (!fs.existsSync(loaderArg)) {
  console.error(`error: loader file not found: ${loaderArg}`);
  console.error("       Build it with devices/nokia-phi/loader/build.sh or use the nokia-phi-efi-direct artifact.");
  process.exit(1);
}
if (!fs.existsSync(kernelArg)) {
  console.error(`error: kernel file not found: ${kernelArg}`);
  process.exit(1);
}

// Windows Boot Manager checks the signature of the EFI application that a
// BCD entry starts. With testsigning + nointegritychecks it runs test-signed
// binaries (self-signed is fine). An unsigned file is rejected with the blue
// :( screen, so require an Authenticode signature.
function readPe(file, name) {
  if (file.length < 0x40 || file[0] !== 0x4d || file[1] !== 0x5a) {
    throw new Error(`${name} does not start with MZ, so it is not a PE/EFI image`);
  }
  const pe = file.readUInt32LE(0x3c);
  if (pe + 24 + 96 > file.length || file.toString("latin1", pe, pe + 4) !== "PE\0\0") {
    throw new Error(`${name} has no PE header`);
  }
  const opt = pe + 24;
  if (file.readUInt16LE(opt) !== 0x10b) {
    throw new Error(`${name} is not a PE32 (ARM32) image`);
  }
  const machine = file.readUInt16LE(pe + 4);
  if (machine !== 0x1c0 && machine !== 0x1c2 && machine !== 0x1c4) {
    throw new Error(`${name} is not an ARM32 PE image (machine 0x${machine.toString(16)})`);
  }
  return {
    pe,
    opt,
    machine,
    subsystem: file.readUInt16LE(opt + 68),
    numDirs: file.readUInt32LE(opt + 92),
  };
}

function checkLoaderEfi(file, name) {
  const pe = readPe(file, name);
  if (pe.subsystem !== 16) {
    throw new Error(`${name} is not a Windows boot application (PE subsystem 16, got ${pe.subsystem})`);
  }
  const dd = pe.opt + 96 + 4 * 8; // data directory 4: certificate table
  if (pe.numDirs < 5 || dd + 8 > file.length) {
    throw new Error(`${name} has no Authenticode signature; Windows Boot Manager rejects unsigned boot applications`);
  }
  const off = file.readUInt32LE(dd);
  const size = file.readUInt32LE(dd + 4);
  if (!off || !size || off + size > file.length) {
    throw new Error(`${name} has no Authenticode signature; Windows Boot Manager rejects unsigned boot applications`);
  }
  return { size, machine: pe.machine };
}

// zImage-nokia-phi-dtb is zImage + appended DTB. The loader installs the
// appended DTB as the EFI device-tree configuration table.
function findAppendedDtb(file, name) {
  for (let off = file.length - 4; off >= 0; off--) {
    if (file.length - off < 40) continue;
    if (file[off] !== 0xd0 || file[off + 1] !== 0x0d || file[off + 2] !== 0xfe || file[off + 3] !== 0xed) continue;
    const total = file.readUInt32BE(off + 4);
    const offStruct = file.readUInt32BE(off + 8);
    const offStrings = file.readUInt32BE(off + 12);
    const version = file.readUInt32BE(off + 20);
    const lastComp = file.readUInt32BE(off + 24);
    if (total >= 40 && total === file.length - off &&
        version >= 16 && version <= 17 && lastComp <= version &&
        offStruct >= 40 && offStruct < total && offStrings >= 40 && offStrings < total) {
      return { off, size: total };
    }
  }
  throw new Error(`${name} has no appended DTB at the end of the file (expected zImage + qcom-msm8960-nokia-phi.dtb)`);
}

function checkKernelEfi(file, name) {
  const pe = readPe(file, name);
  if (pe.subsystem !== 10 && pe.subsystem !== 16) {
    throw new Error(`${name} is not an EFI application (PE subsystem ${pe.subsystem})`);
  }
  const dtb = findAppendedDtb(file, name);
  return { dtb, machine: pe.machine };
}

const loader = fs.readFileSync(loaderArg);
let loaderInfo;
try {
  loaderInfo = checkLoaderEfi(loader, loaderArg);
} catch (e) {
  console.error(`error: ${e.message}`);
  process.exit(1);
}

const kernel = fs.readFileSync(kernelArg);
let kernelInfo;
try {
  kernelInfo = checkKernelEfi(kernel, kernelArg);
} catch (e) {
  console.error(`error: ${e.message}`);
  process.exit(1);
}

// Own backup name: the normal installer writes BCD.cheipbak, and this entry
// must not be mixed with that one. Never touch the real BCD without a copy.
const backup = path.join(bootDir, "BCD.cheipdirbak");
if (!fs.existsSync(backup)) {
  fs.copyFileSync(bcdFile, backup);
  console.log("backup written: BCD.cheipdirbak");
} else {
  console.log("backup already exists: BCD.cheipdirbak (left untouched)");
}

fs.writeFileSync(path.join(sysBoot, LOADER_NAME), loader);
console.log(`wrote ${path.join(sysBoot, LOADER_NAME)} (${loader.length} bytes, boot application, Authenticode signature ${loaderInfo.size} bytes)`);
fs.writeFileSync(path.join(sysBoot, KERNEL_NAME), kernel);
console.log(`wrote ${path.join(sysBoot, KERNEL_NAME)} (${kernel.length} bytes, EFI stub kernel + ${kernelInfo.dtb.size} byte DTB at offset ${kernelInfo.dtb.off})`);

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
  3. The rootfs image must be at C:\\\\Data\\\\Linux\\\\nokia-phi.img on the Data partition.
     The loader starts \\Windows\\System32\\Boot\\cheipdir.efi (the EFI-stub kernel
     with appended DTB, built-in initramfs and built-in cmdline). No lk1st or
     extlinux is used.

To undo:
  1. Copy ${path.join(bootDir, "BCD.cheipdirbak")} over BCD.
  2. Delete ${path.join(sysBoot, LOADER_NAME)} and ${path.join(sysBoot, KERNEL_NAME)}.
  3. Delete cheipshim.efi next to them if an older run of this script wrote it.
  4. Leave emmc_appsboot.mbn on the EFIESP root if the normal Cheip OS chain is
     installed; this script does not write or remove it.
  5. If the normal installer ran after this script, its BCD.cheipbak has the
     test entry but BCD.cheipdirbak has no normal Cheip OS entry: run the
     installer boot menu step again after the copy.
     BCD.cheipbak is not touched by this script.
`);
