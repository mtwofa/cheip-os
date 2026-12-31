// cheipldr.efi: a Windows Boot Manager application for the Nokia Lumia 920
// (MSM8960, ARMv7) that starts the Cheip OS EFI-stub kernel.
//
// Boot flow: bootmgr -> BlApplicationEntry -> switch back to the firmware's
// MMU/exception context (same steps as imbushuo's BootShim and
// msshhp/lumia822-linux loader/loader.c) -> efi_main:
//   - finds the EFIESP volume and reads
//     \Windows\System32\Boot\cheipdir.efi (zImage-nokia-phi-dtb: EFI-stub
//     zImage + appended DTB + built-in initramfs + built-in cmdline)
//   - finds the appended DTB at the end of that file and installs it as the
//     EFI device-tree configuration table. The ARM EFI stub reads the DTB
//     from the configuration table; it does not use the appended copy alone.
//     No separate DTB, initramfs or cmdline file is needed.
//   - leaves the GOP framebuffer (0x80400000 on the Lumia 920) as the firmware
//     set it up and starts battery charging through the firmware battery
//     protocol, as UEFI-code/LumiaToy does
//   - LoadImage/StartImage the kernel
//
// Constraints found on the Lumia firmware (see lumia822-linux
// docs/boot-chain.md): no NEON/VFP code (-mfpu=none, no vectorization), no
// MOVW/MOVT relocations (only IMAGE_REL_BASED_HIGHLOW fixups), and no writes
// to the loader's own .data after the context switch. All mutable state is on
// the stack or in pool memory.
#include <stdint.h>
#include <stddef.h>

typedef uint16_t CHAR16;
typedef void *EFI_HANDLE;
typedef uintptr_t EFI_STATUS;
typedef uintptr_t UINTN;
typedef struct { uint32_t d1; uint16_t d2, d3; uint8_t d4[8]; } EFI_GUID;

#define EFI_SUCCESS 0
#define EFI_ERR(x) ((EFI_STATUS)(0x80000000u | (x)))
#define EFI_BUFFER_TOO_SMALL EFI_ERR(5)
#define EFI_NOT_FOUND EFI_ERR(14)
#define EFI_ERROR(s) (((intptr_t)(s)) < 0)

typedef struct { uint64_t Signature; uint32_t Revision, HeaderSize, CRC32, Reserved; } EFI_TABLE_HEADER;

typedef struct SIMPLE_TEXT_OUTPUT {
    EFI_STATUS (*Reset)(struct SIMPLE_TEXT_OUTPUT *, uint8_t);
    EFI_STATUS (*OutputString)(struct SIMPLE_TEXT_OUTPUT *, const CHAR16 *);
} SIMPLE_TEXT_OUTPUT;

typedef struct {
    EFI_TABLE_HEADER Hdr;
    void *RaiseTPL, *RestoreTPL;
    EFI_STATUS (*AllocatePages)(int Type, int MemType, UINTN Pages, uint64_t *Memory);
    void *FreePages;
    EFI_STATUS (*GetMemoryMap)(UINTN *Size, void *Map, UINTN *Key, UINTN *DescSize, uint32_t *DescVersion);
    EFI_STATUS (*AllocatePool)(int MemType, UINTN Size, void **Buffer);
    EFI_STATUS (*FreePool)(void *);
    void *CreateEvent, *SetTimer, *WaitForEvent, *SignalEvent, *CloseEvent, *CheckEvent;
    void *InstallProtocolInterface, *ReinstallProtocolInterface, *UninstallProtocolInterface;
    EFI_STATUS (*HandleProtocol)(EFI_HANDLE, const EFI_GUID *, void **);
    void *Reserved, *RegisterProtocolNotify, *LocateHandle, *LocateDevicePath;
    EFI_STATUS (*InstallConfigurationTable)(const EFI_GUID *, void *);
    EFI_STATUS (*LoadImage)(uint8_t BootPolicy, EFI_HANDLE Parent, void *DevicePath, void *Source, UINTN Size, EFI_HANDLE *Image);
    EFI_STATUS (*StartImage)(EFI_HANDLE, UINTN *ExitDataSize, CHAR16 **ExitData);
    void *Exit, *UnloadImage, *ExitBootServices, *GetNextMonotonicCount;
    EFI_STATUS (*Stall)(UINTN Microseconds);
    void *SetWatchdogTimer;
    void *ConnectController, *DisconnectController, *OpenProtocol, *CloseProtocol, *OpenProtocolInformation, *ProtocolsPerHandle;
    EFI_STATUS (*LocateHandleBuffer)(int SearchType, const EFI_GUID *, void *Key, UINTN *Count, EFI_HANDLE **Buffer);
    EFI_STATUS (*LocateProtocol)(const EFI_GUID *, void *Registration, void **Interface);
    EFI_STATUS (*InstallMultipleProtocolInterfaces)(EFI_HANDLE *, ...);
} EFI_BOOT_SERVICES;

typedef struct {
    EFI_TABLE_HEADER Hdr;
    CHAR16 *FirmwareVendor;
    uint32_t FirmwareRevision;
    EFI_HANDLE ConsoleInHandle; void *ConIn;
    EFI_HANDLE ConsoleOutHandle; SIMPLE_TEXT_OUTPUT *ConOut;
    EFI_HANDLE StandardErrorHandle; void *StdErr;
    void *RuntimeServices;
    EFI_BOOT_SERVICES *BootServices;
} EFI_SYSTEM_TABLE;

typedef struct {
    uint32_t Revision;
    EFI_HANDLE ParentHandle;
    EFI_SYSTEM_TABLE *SystemTable;
    EFI_HANDLE DeviceHandle;
    void *FilePath, *Reserved;
    uint32_t LoadOptionsSize;
    void *LoadOptions;
} EFI_LOADED_IMAGE;

typedef struct EFI_FILE {
    uint64_t Revision;
    EFI_STATUS (*Open)(struct EFI_FILE *, struct EFI_FILE **, const CHAR16 *, uint64_t Mode, uint64_t Attr);
    EFI_STATUS (*Close)(struct EFI_FILE *);
    void *Delete;
    EFI_STATUS (*Read)(struct EFI_FILE *, UINTN *Size, void *Buffer);
    void *Write;
    EFI_STATUS (*GetPosition)(struct EFI_FILE *, uint64_t *);
    EFI_STATUS (*SetPosition)(struct EFI_FILE *, uint64_t);
} EFI_FILE;

typedef struct { uint64_t Revision; EFI_STATUS (*OpenVolume)(void *This, EFI_FILE **Root); } EFI_SIMPLE_FS;

typedef struct {
    uint32_t Version, HorizontalResolution, VerticalResolution, PixelFormat;
    uint32_t PixelMask[4];
    uint32_t PixelsPerScanLine;
} GOP_MODE_INFO;
typedef struct {
    uint32_t MaxMode, Mode;
    GOP_MODE_INFO *Info;
    UINTN SizeOfInfo;
    uint64_t FrameBufferBase;
    UINTN FrameBufferSize;
} GOP_MODE;
typedef struct { void *QueryMode, *SetMode, *Blt; GOP_MODE *Mode; } GOP;

typedef struct {
    void *Event;
    EFI_STATUS Status;
} EFI_BATTERY_TOKEN;

typedef struct {
    EFI_STATUS (*GetBatteryStatus)(void *This, uint32_t *StateOfCharge, uint32_t *RatedCapacity, int32_t *ChargeCurrent);
    EFI_STATUS (*ChargeBattery)(void *This, uint32_t MaximumCurrent, uint32_t TargetStateOfCharge, EFI_BATTERY_TOKEN *Token);
    uint32_t Revision;
    void *GetBatteryInformation;
} EFI_BATTERY_CHARGING;

static const EFI_GUID LoadedImageGuid = {0x5B1B31A1, 0x9562, 0x11d2, {0x8E, 0x3F, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B}};
static const EFI_GUID SimpleFsGuid = {0x964E5B22, 0x6459, 0x11d2, {0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B}};
static const EFI_GUID DeviceTreeGuid = {0xb1b621d5, 0xf19c, 0x41a5, {0x83, 0x0b, 0xd9, 0x15, 0x2c, 0x69, 0xaa, 0xe0}};
static const EFI_GUID GopGuid = {0x9042a9de, 0x23dc, 0x4a38, {0x96, 0xfb, 0x7a, 0xde, 0xd0, 0x80, 0x51, 0x6a}};
static const EFI_GUID BatteryChargingGuid = {0x840cb643, 0x8198, 0x428a, {0xa8, 0xb3, 0xa0, 0x72, 0xce, 0x57, 0xcd, 0xb9}};

// Relocation-parity pad: every working Lumia build had an odd number of real
// HIGHLOW fixups (the relocation block then ends with an ABSOLUTE pad entry,
// like BootShim). build.sh toggles RELOC_PAD to keep the count odd.
#ifdef RELOC_PAD
__attribute__((used)) static const void *const RelocPad = &RelocPad;
#endif

void *memset(void *d, int c, size_t n) { volatile uint8_t *p = d; while (n--) *p++ = (uint8_t)c; return d; }
void *memcpy(void *d, const void *s, size_t n) { volatile uint8_t *p = d; const uint8_t *q = s; while (n--) *p++ = *q++; return d; }

typedef struct { EFI_SYSTEM_TABLE *ST; EFI_BOOT_SERVICES *BS; } CTX;

// The firmware console only gets drawn while the CPU idles, so pause after
// every message; otherwise a later hang would leave nothing on screen.
static void Say(CTX *c, const CHAR16 *s)
{
    c->ST->ConOut->OutputString(c->ST->ConOut, s);
    c->BS->Stall(1000 * 1000);
}

static void SayHex(CTX *c, const CHAR16 *label, uintptr_t v)
{
    CHAR16 b[16];
    Say(c, label);
    b[0] = (CHAR16)'0'; b[1] = (CHAR16)'x';
    for (int i = 0; i < 8; i++) b[2 + i] = (CHAR16)"0123456789abcdef"[(v >> (28 - 4 * i)) & 15];
    b[10] = (CHAR16)'\r'; b[11] = (CHAR16)'\n'; b[12] = 0;
    Say(c, b);
}

static uint32_t Be32(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

// The appended DTB ends exactly at the end of zImage-nokia-phi-dtb (cat zImage
// dtb). Find it and check the FDT header before installing it.
static int FindAppendedDtb(const uint8_t *buf, UINTN size, UINTN *outOff, UINTN *outSize)
{
    if (size < 40) return 0;
    UINTN off = size - 4;
    for (;;) {
        if (size - off >= 40 &&
            buf[off] == 0xd0 && buf[off + 1] == 0x0d && buf[off + 2] == 0xfe && buf[off + 3] == 0xed) {
            uint32_t total = Be32(buf + off + 4);
            uint32_t offStruct = Be32(buf + off + 8);
            uint32_t offStrings = Be32(buf + off + 12);
            uint32_t version = Be32(buf + off + 20);
            uint32_t lastComp = Be32(buf + off + 24);
            if (total >= 40 && (UINTN)total == size - off &&
                version >= 16 && version <= 17 && lastComp <= version &&
                offStruct >= 40 && offStruct < total && offStrings >= 40 && offStrings < total) {
                *outOff = off;
                *outSize = (UINTN)total;
                return 1;
            }
        }
        if (off == 0) break;
        off--;
    }
    return 0;
}

static EFI_STATUS ReadFile(CTX *c, EFI_FILE *Root, const CHAR16 *Path, void **Data, UINTN *Size)
{
    EFI_FILE *f;
    EFI_STATUS s = Root->Open(Root, &f, Path, 1 /* read */, 0);
    if (EFI_ERROR(s)) return s;
    uint64_t end = 0;
    f->SetPosition(f, 0xFFFFFFFFFFFFFFFFull);
    f->GetPosition(f, &end);
    f->SetPosition(f, 0);
    *Size = (UINTN)end;
    s = c->BS->AllocatePool(2 /* EfiLoaderData */, *Size + 1, Data);
    if (!EFI_ERROR(s)) s = f->Read(f, Size, *Data);
    f->Close(f);
    return s;
}

static EFI_STATUS efi_main(EFI_HANDLE ImageHandle, EFI_SYSTEM_TABLE *SystemTable)
{
    CTX ctx = {SystemTable, SystemTable->BootServices}, *c = &ctx;
    EFI_BOOT_SERVICES *BS = ctx.BS;
    EFI_STATUS s;

    Say(c, u"\r\nCheip OS loader (cheipldr.efi) for Lumia 920\r\n[1] locate EFIESP\r\n");
    UINTN count = 0; EFI_HANDLE *handles = NULL; EFI_FILE *root = NULL; EFI_HANDLE fsHandle = NULL;
    s = BS->LocateHandleBuffer(2 /* ByProtocol */, &SimpleFsGuid, NULL, &count, &handles);
    if (EFI_ERROR(s)) { SayHex(c, u"LocateHandleBuffer failed ", s); return s; }
    SayHex(c, u"[2] volumes: ", count);

    void *kernel = NULL; UINTN kernelSize = 0;
    for (UINTN i = 0; i < count && !kernel; i++) {
        EFI_SIMPLE_FS *fs;
        if (EFI_ERROR(BS->HandleProtocol(handles[i], &SimpleFsGuid, (void **)&fs))) continue;
        EFI_FILE *r;
        if (EFI_ERROR(fs->OpenVolume(fs, &r))) continue;
        if (!EFI_ERROR(ReadFile(c, r, u"\\Windows\\System32\\Boot\\cheipdir.efi", &kernel, &kernelSize))) {
            fsHandle = handles[i]; root = r;
        } else {
            kernel = NULL;
            if (!EFI_ERROR(ReadFile(c, r, u"\\cheipdir.efi", &kernel, &kernelSize))) {
                fsHandle = handles[i]; root = r;
            } else kernel = NULL;
        }
    }
    if (!kernel) {
        Say(c, u"\\Windows\\System32\\Boot\\cheipdir.efi not found on any volume\r\n");
        return EFI_NOT_FOUND;
    }
    (void)root;
    SayHex(c, u"[3] kernel size ", kernelSize);

    UINTN dtbOff = 0, dtbSize = 0;
    if (!FindAppendedDtb((const uint8_t *)kernel, kernelSize, &dtbOff, &dtbSize)) {
        Say(c, u"no appended DTB at the end of cheipdir.efi\r\n");
        return EFI_NOT_FOUND;
    }
    void *dtb = (uint8_t *)kernel + dtbOff;
    s = BS->InstallConfigurationTable(&DeviceTreeGuid, dtb);
    SayHex(c, u"[4] appended DTB offset ", dtbOff);
    SayHex(c, u"    DTB size ", dtbSize);
    SayHex(c, u"    DTB config table status ", s);

    GOP *gop = NULL;
    s = BS->LocateProtocol(&GopGuid, NULL, (void **)&gop);
    if (!EFI_ERROR(s) && gop && gop->Mode && gop->Mode->Info) {
        SayHex(c, u"[5] GOP framebuffer ", (uintptr_t)gop->Mode->FrameBufferBase);
        SayHex(c, u"    width ", gop->Mode->Info->HorizontalResolution);
        SayHex(c, u"    height ", gop->Mode->Info->VerticalResolution);
        SayHex(c, u"    stride ", gop->Mode->Info->PixelsPerScanLine);
        SayHex(c, u"    format ", gop->Mode->Info->PixelFormat);
    } else SayHex(c, u"[5] no GOP, status ", s);

    EFI_BATTERY_CHARGING *bat = NULL;
    s = BS->LocateProtocol(&BatteryChargingGuid, NULL, (void **)&bat);
    if (!EFI_ERROR(s) && bat) {
        uint32_t soc = 0, rated = 0; int32_t current = 0;
        if (bat->GetBatteryStatus) bat->GetBatteryStatus(bat, &soc, &rated, &current);
        EFI_BATTERY_TOKEN token; token.Event = NULL; token.Status = 0;
        EFI_STATUS cs = 0;
        if (bat->ChargeBattery) cs = bat->ChargeBattery(bat, 1500, 100, &token);
        SayHex(c, u"    battery state of charge ", soc);
        SayHex(c, u"    battery charge status ", cs);
    } else Say(c, u"    no battery charging protocol\r\n");

    EFI_HANDLE kh = NULL;
    // Load only the zImage PE part; the appended DTB stays in our pool buffer
    // and is passed through the configuration table above.
    s = BS->LoadImage(0, ImageHandle, NULL, kernel, dtbOff, &kh);
    SayHex(c, u"[6] LoadImage status ", s);
    if (EFI_ERROR(s)) return s;
    EFI_LOADED_IMAGE *li = NULL;
    if (!EFI_ERROR(BS->HandleProtocol(kh, &LoadedImageGuid, (void **)&li)) && li) {
        li->DeviceHandle = fsHandle;
        li->LoadOptions = NULL;
        li->LoadOptionsSize = 0;
    }

    Say(c, u"[7] starting kernel (built-in cmdline, initramfs and DTB)\r\n");
    BS->Stall(1000 * 1000);
    s = BS->StartImage(kh, NULL, NULL);
    SayHex(c, u"[8] StartImage returned ", s);
    return s;
}

// ---------------------------------------------------------------------------------------------
// Boot manager application entry: same context switch as BootShim's
// SwitchToRealModeContext / msshhp/lumia822-linux BlApplicationEntry.
typedef struct {
    uint32_t Version, Unknown;
    EFI_HANDLE ImageHandle;
    EFI_SYSTEM_TABLE *SystemTable;
    uint32_t Control, Vbar, Reserved, Reserved2, IdSvcRW;     // ARM_EXCEPTION_STATE
    char MpExtensions;                                        // ARM_MM_STATE
    uint32_t HardwarePageDirectory, TTB_Config, SoftwarePageDirectory, MappedHardwarePageDirectory;
    uint32_t InterruptState;
} BL_FIRMWARE_DESCRIPTOR;

#define MCR(v, crn, op1, crm, op2) __asm__ volatile("mcr p15, " #op1 ", %0, c" #crn ", c" #crm ", " #op2 :: "r"(v) : "memory")
#define DSB() __asm__ volatile("dsb sy" ::: "memory")
#define ISB() __asm__ volatile("isb sy" ::: "memory")

int BlApplicationEntry(uint8_t *Params, void *LibraryParams)
{
    (void)LibraryParams;
    if (!Params) return (int)0xC000000D; // STATUS_INVALID_PARAMETER
    BL_FIRMWARE_DESCRIPTOR *fd = (BL_FIRMWARE_DESCRIPTOR *)(Params + *(volatile uint32_t *)(Params + 48));

    __asm__ volatile("cpsid i" ::: "memory");
    MCR(fd->HardwarePageDirectory | fd->TTB_Config, 2, 0, 0, 0);   // TTBR0
    ISB();
    MCR(0, 8, 0, 7, 0);                                             // TLBIALL
    MCR(0, 7, 0, 5, 6);                                             // BPIALL
    DSB(); ISB();
    MCR(fd->IdSvcRW, 13, 0, 0, 4);                                  // TPIDRPRW
    DSB();
    MCR(fd->Control, 1, 0, 0, 0);                                   // SCTLR
    MCR(0, 7, 0, 5, 6);
    DSB(); ISB();
    MCR(fd->Vbar, 12, 0, 0, 0);                                     // VBAR
    ISB();
    if (fd->InterruptState) __asm__ volatile("cpsie i" ::: "memory");

    if (fd->SystemTable) {
        // Without this first console write + 3 s stall straight after the
        // context switch the loader hangs silently on this firmware.
        static const uint16_t hello[] = u"\r\n\r\n   Cheip OS loader starting\r\n";
        uint8_t *st = (uint8_t *)fd->SystemTable;
        SIMPLE_TEXT_OUTPUT *out = *(SIMPLE_TEXT_OUTPUT **)(st + 0x2c);
        out->OutputString(out, hello);
        (*(EFI_STATUS (**)(UINTN))(*(uint8_t **)(st + 0x3c) + 136))(3u * 1000u * 1000u);
        efi_main(fd->ImageHandle, fd->SystemTable);
        fd->SystemTable->BootServices->Stall(20 * 1000 * 1000);  // leave messages visible on failure
    }
    return 0;
}
