// SPDX-License-Identifier: AGPL-3.0-or-later
//
// dyld's public functions (dlopen, dlsym, etc.) are thin stubs that load dyld's API object and call a function of its
// table: adrp + ldr (the object), ldr (its table), then a load of the function at a fixed offset. Decoding those
// instructions gives the table slot, which is made writable for a moment and pointed somewhere else.

#import "DyldHook.h"
#import <dlfcn.h>
#import <mach/mach.h>

// Devices with TPRO keep dyld's data read-only through vm_protect; these switch it for this thread (not in the SDK).
static bool (*TproSupported)(void);
static void (*TproToRW)(void), (*TproToRO)(void);

static uint64_t AdrpTarget(uint32_t ins, uint64_t pc) {
    if ((ins & 0x9F000000) != 0x90000000) return 0;
    int64_t imm = ((ins >> 29) & 0x3) | (((ins >> 5) & 0x7FFFF) << 2);
    if (imm & (1 << 20)) imm -= (1 << 21);              // sign-extend 21 bits
    return (pc & ~0xFFFULL) + (uint64_t)(imm << 12);
}

static uint64_t AdrpLdrTarget(uint32_t adrp, uint32_t ldr, uint64_t pc) {
    uint64_t page = AdrpTarget(adrp, pc);
    if (!page || (adrp & 0x1F) != ((ldr >> 5) & 0x1F) || (ldr & 0xFFC00000) != 0xF9400000) return 0;
    return page + (((ldr >> 10) & 0xFFF) << 3);
}

static BOOL Write(void **slot, void *value) {
    mach_vm_address_t address = (mach_vm_address_t)slot;
    kern_return_t kr = vm_protect(mach_task_self(), address, sizeof(void *), false,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    BOOL tpro = NO;
    if (kr != KERN_SUCCESS) {
        TproSupported = dlsym(RTLD_DEFAULT, "os_tpro_is_supported");
        TproToRW = dlsym(RTLD_DEFAULT, "os_thread_self_restrict_tpro_to_rw");
        TproToRO = dlsym(RTLD_DEFAULT, "os_thread_self_restrict_tpro_to_ro");
        if (!TproSupported || !TproToRW || !TproToRO || !TproSupported()) return NO;
        TproToRW();
        tpro = YES;
    }
    *slot = value;
    if (tpro) TproToRO();
    else vm_protect(mach_task_self(), address, sizeof(void *), false, VM_PROT_READ);
    return YES;
}

BOOL GuestHookDyldAPI(const char *name, uint32_t skip, void **original, void *replacement) {
    uint32_t *function = dlsym(RTLD_DEFAULT, name);
    if (!function) return NO;
    uint32_t *p = NULL;
    for (uint32_t *cur = function + skip; cur < function + 200; cur++) {
        if ((cur[0] & 0x9F000000) == 0x90000000 && (cur[1] & 0xFFC00000) == 0xF9400000 &&
            (cur[2] & 0xFFC00000) == 0xF9400000) { p = cur; break; }
    }
    if (!p) return NO;
    void **apis = (void **)AdrpLdrTarget(p[0], p[1], (uint64_t)p);
    if (!apis || !*apis) return NO;
    uint8_t *table = *(uint8_t **)*apis;
    uint8_t *slot;
    uint32_t mov = p[6];
    if ((mov & 0x7F800000) == 0x52800000) {             // arm64e: mov imm16, add, ldraa
        slot = table + ((mov & 0x1FFFE0) >> 5);
    } else if ((mov & 0xFFE00C00) == 0xF8400C00) {      // arm64e: ldr with pre-index
        slot = table + ((mov & 0x1FF000) >> 12);
    } else {                                            // arm64: ldr x16, [x16, #offset]
        uint32_t ldr = p[3];
        if ((ldr & 0xBFC00000) != 0xB9400000) return NO;
        slot = table + (((ldr & 0x3FFC00) >> 10) << ((ldr & 0xC0000000) >> 30));
    }
    if (original) *original = *(void **)slot;
    return Write((void **)slot, replacement);
}
