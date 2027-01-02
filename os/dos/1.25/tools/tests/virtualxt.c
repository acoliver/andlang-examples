// Headless frontend for the pinned VirtualXT PC/XT core. Include the core so
// the test can read CGA text RAM without a window or a second video renderer.
#include <stdio.h>
#include <string.h>
#include <time.h>
#include "vxt.c"

static size_t disk_read(void *f, void *p, size_t n) { return fread(p, 1, n, f); }
static size_t disk_write(void *f, const void *p, size_t n) { return fwrite(p, 1, n, f); }
static size_t disk_seek(void *f, size_t pos, int origin) {
    if (fseek(f, (long)pos, origin)) { perror("floppy seek"); exit(1); }
    return (size_t)ftell(f);
}
static struct tm *date_time(void *t) { return localtime(t); }
static unsigned short millis(void *p) { return 0; }
static vxt_key_t key(void *p) { return (vxt_key_t){ VXT_KEY_INVALID, 0 }; }
static void video_init(void *p, vxt_mode_t mode, int w, int h) {}
static byte *pixels(void *p) { static byte buf[640*400]; return buf; }
static void text(byte *a, byte *b, byte c, byte d, byte e) {}

// The reference BIOS writes its console to port E9h. The port uses INT 10h.
static char console[4096];
static size_t used;
static int select_port(void *p, word port, int out) { return out && port == 0xe9; }
static byte input(void *p, word port) { return 0; }
static void output(void *p, word port, byte value) {
    if (used < sizeof console - 1) console[used++] = value;
}
static void screen(vxt_emulator_t *xt) {
    used = 0;
    for (int i = 0; i < 2000; ++i) {
        byte c = xt->mem[0xb8000 + 2*i];
        console[used++] = (c >= 32 && c < 127) ? c : ' ';
        if (i % 80 == 79) console[used++] = '\n';
    }
    console[used] = 0;
}

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    int port = !strcmp(argv[1], "port");
    FILE *file = fopen(argv[2], "rb+");
    if (!file) { perror(argv[2]); return 1; }
    time_t now = time(NULL);
    vxt_clock_t clk = { &now, date_time, millis };
    vxt_video_t video = { NULL, key, video_init, pixels, text };
    vxt_drive_t floppy = { file, 1, disk_read, disk_write, disk_seek };
    vxt_port_map_t debug = { NULL, select_port, input, output };
    vxt_emulator_t *xt = vxt_open(&video, &clk, VXT_INTERNAL_MEMORY);
    vxt_set_port_map(xt, &debug);
    vxt_replace_floppy(xt, &floppy);
    int ok = 0;
    for (unsigned i = 1; i <= 300000000; ++i) {
        int running = vxt_step(xt);
        if (running && i % 65536) continue;
        if (port) screen(xt);
        // CS, PSP:2 and INT 12h in KiB, printed by the same COM on both disks.
        char *end = strstr(console, " A000 0280 ");
        if (end && end >= console + 4 && strspn(end - 4, "0123456789ABCDEF") == 4 &&
            (!port || (strstr(console, "AndLang COMMAND") && strstr(console, "A:PROBE")))) {
            fprintf(stderr, "%s: %u steps, probe %.14s\n", argv[1], i, end - 4);
            printf("%.9s\n", end - 4);
            ok = 1;
            break;
        }
        if (!running) break;
    }
    if (!ok) fprintf(stderr, "%s: missing 640 KiB probe output:\n%s\n", argv[1], console);
    vxt_close(xt);
    fclose(file);
    return !ok;
}
