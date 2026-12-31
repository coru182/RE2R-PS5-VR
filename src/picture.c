// SPDX-License-Identifier: GPL-3.0-or-later
/* The pictures the game makes for the TV. It has three, 3840 x 2160, and draws each finished frame into
 * the next one; the GPU writes the number of the last one it finished. The headset reads them where they
 * are: nothing is copied. */
#include "module.h"

static uint32_t target[16]; /* the registers of the game's colour target */
static uint64_t places[6];  /* of the pictures and of their compression data */
uint32_t picture_w, picture_h;

#define FIELD(type, at) (*(volatile type *)(uintptr_t)(B->output + (at)))
#define PAIR(i) FIELD(uint32_t, O_TARGET + (i) * 8 + 4)

static uint64_t place(int i) { return FIELD(uint64_t, (i < 3 ? O_COLOR : O_META) + i % 3 * 8); }
bool picture_open(void) {
    for (int i = 0; i < 16; i++)
        target[i] = PAIR(i);
    for (int i = 0; i < 6; i++)
        places[i] = place(i);
    picture_w = (target[T_SIZE] >> 14 & 0x3fff) + 1;
    picture_h = (target[T_SIZE] & 0x3fff) + 1;
    const uint32_t format = target[T_INFO] >> 2 & 31;
    say("the game's picture: %d x %d, %s, %s, HDR %s, %d in use, frame %d", (int)picture_w, (int)picture_h,
        format == 9 ? "10 bits" : format == 10 ? "8 bits" : "format not known", target[T_INFO] & INFO_COMPRESSED ? "compressed" : "plain",
        FIELD(uint8_t, O_HDR) ? "ON (colours will be wrong)" : "off", FIELD(uint8_t, O_TWO) ? 2 : 3, (int)picture_done());
    return format == 9 || format == 10;
}

bool picture_moved(void) {
    for (int i = 0; i < 6; i++)
        if (places[i] != place(i))
            return true;
    return PAIR(T_SIZE) != target[T_SIZE];
}

/* The descriptor a shader reads the picture with: what the game's own library makes of the same registers. */
void picture_texture(uint32_t t[8], int i, bool compressed) {
    const uint64_t color = FIELD(uint64_t, O_COLOR + i * 8), meta = FIELD(uint64_t, O_META + i * 8);
    const bool ten = (target[T_INFO] >> 2 & 31) == 9, swapped = (target[T_INFO] >> 11 & 3) == 1;
    const uint32_t w = picture_w - 1, h = picture_h - 1, c = target[T_COMPRESSION];
    memset(t, 0, 32);
    t[0] = (uint32_t)(color >> 8);
    t[1] = (uint32_t)(color >> 40) | (ten ? 50u : 56u) << 20 | (w & 3) << 30;
    t[2] = w >> 2 | h << 14;
    t[3] = (swapped ? 0xf2eu : 0xfacu) | (target[T_LAYOUT] >> 14 & 31) << 20 | 9u << 28;
    t[5] = 7u << 20;
    if (compressed) {
        t[6] = 1u << 22 | 1u << 21 | 1u << 19 | (c >> 5 & 3) << 17 | (c >> 2 & 3) << 15 | (uint32_t)(meta >> 8 & 0xff) << 24;
        t[7] = (uint32_t)(meta >> 16);
    }
}

int picture_output(void) { return FIELD(int, O_VIDEO); }
uint32_t picture_done(void) { return (uint32_t)*(volatile uint64_t *)(uintptr_t)FIELD(uint64_t, O_DONE); }
uint32_t picture_next(void) { return FIELD(uint32_t, O_NEXT); }
uint32_t picture_sent(void) { return FIELD(uint32_t, O_SENT); }
int picture_of(uint32_t frame) { return (int)(FIELD(uint8_t, O_TWO) ? frame & 1 : frame % 3); }

/* Without the bit the game writes every pixel plainly. The compression data has to say so too, or the TV's
 * copy goes on being read as compressed. */
static bool asked, marked;
static uint32_t since;
static void mark_plain(void) {
    for (int i = 0; i < 3; i++) {
        uint8_t *const meta = (uint8_t *)(uintptr_t)FIELD(uint64_t, O_META + i * 8);
        void *first = NULL, *last = NULL;
        int prot = 0;
        const int rc = F->sceKernelQueryMemoryProtection ? F->sceKernelQueryMemoryProtection(meta, &first, &last, &prot) : -1;
        const bool ours = !rc && (prot & 2) && (uint8_t *)last >= meta + META_BYTES - 1 && picture_w == 3840;
        say("compression data %d -> 0x%x, access 0x%x: %s", i, (unsigned)rc, (unsigned)prot, ours ? "marked as plain" : "left alone (the TV can look broken)");
        if (!ours)
            continue;
        memset(meta, 0xff, META_BYTES);
        for (uint32_t k = 0; k < META_BYTES; k += 64)
            __asm__ volatile("clflush (%0)" : : "r"(meta + k) : "memory");
        __asm__ volatile("mfence" : : : "memory");
    }
}
void picture_ask(bool plain) {
    PAIR(T_INFO) = plain ? target[T_INFO] & ~INFO_COMPRESSED : target[T_INFO];
    asked = plain;
    marked = false;
    since = picture_done();
}
bool picture_plain(void) {
    if (!asked || picture_done() - since < 5) /* until nothing compressed is on its way */
        return false;
    if (!marked && target[T_INFO] & INFO_COMPRESSED)
        mark_plain();
    marked = true;
    return true;
}
