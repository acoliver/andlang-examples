/* Terminal support for the Andlang Pong game: raw mode, non-blocking key
 * reads, window size, sleep, and terminal restore on exit.
 *
 * Built as a static library and linked with `@link("pong_term")`. The
 * functions are deliberately small and auditable: the only OS interfaces
 * they touch are termios, ioctl, poll, read, nanosleep and atexit. */
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>
#include <sys/ioctl.h>

static struct termios g_saved;
static int g_raw = 0;

int term_resized(void);

/* Restore the terminal no matter how the program ends: normal exit, panic
 * exit (exit(101)), or a signal that runs atexit handlers. */
static void term_at_exit(void) {
    if (g_raw) tcsetattr(STDIN_FILENO, TCSADRAIN, &g_saved);
}

int term_init(void) {
    if (!isatty(STDIN_FILENO)) return -1;
    if (tcgetattr(STDIN_FILENO, &g_saved) != 0) return -1;
    struct termios raw = g_saved;
    raw.c_iflag &= ~(unsigned)(IXON | ICRNL | INLCR | IGNCR | ISTRIP | INPCK);
    /* The game draws with \n line endings and needs each newline to also
     * return the cursor to column 0, so force OPOST|ONLCR on rather than
     * trusting whatever the terminal had. Without ONLCR every line starts
     * where the previous ended and the board renders as a diagonal smear. */
    raw.c_oflag |= (unsigned)(OPOST | ONLCR);
    raw.c_lflag &= ~(unsigned)(ECHO | ICANON | IEXTEN | ISIG);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSADRAIN, &raw) != 0) return -1;
    g_raw = 1;
    atexit(term_at_exit);
    term_resized(); /* seed the size baseline so the first frame is not a "resize" */
    return 0;
}

void term_restore(void) {
    if (g_raw) {
        tcsetattr(STDIN_FILENO, TCSADRAIN, &g_saved);
        g_raw = 0;
    }
}

/* One key, or -1 when none is pending. A press of an arrow key arrives as
 * three bytes (ESC [ A/B/C/D); the first two are dropped and the letter is
 * returned as 'w'/'s'/'a'/'d' for up/down/left/right, so the game sees the
 * same codes regardless of terminal. 'q' quits, anything else is -1. */
int term_key(void) {
    unsigned char c;
    ssize_t n = read(STDIN_FILENO, &c, 1);
    if (n != 1) return -1;
    if (c != 0x1b) return (int)c;
    /* Escape sequence: drain whatever follows immediately. */
    unsigned char seq[2];
    ssize_t m = read(STDIN_FILENO, seq, 2);
    if (m != 2) return -1;
    if (seq[0] != '[') return -1;
    switch (seq[1]) {
        case 'A': return 'w';
        case 'B': return 's';
        case 'C': return 'd';
        case 'D': return 'a';
        default: return -1;
    }
}

/* Terminal size in columns and rows. Returns 0, or -1 if unavailable. */
int term_size(int *cols, int *rows) {
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) != 0) return -1;
    if (ws.ws_col == 0 || ws.ws_row == 0) return -1;
    *cols = (int)ws.ws_col;
    *rows = (int)ws.ws_row;
    return 0;
}

/* 1 if the window was resized since the last call, 0 otherwise. The
 * game reads the new size and rebuilds its board when this is 1. */
static int g_last_cols = 0;
static int g_last_rows = 0;
int term_resized(void) {
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) != 0) return 0;
    if ((int)ws.ws_col != g_last_cols || (int)ws.ws_row != g_last_rows) {
        g_last_cols = (int)ws.ws_col;
        g_last_rows = (int)ws.ws_row;
        return 1;
    }
    return 0;
}

/* Sleep for `ms` milliseconds. */
void term_sleep(int ms) {
    if (ms <= 0) return;
    struct timespec req;
    req.tv_sec = ms / 1000;
    req.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&req, NULL);
}

/* Write `n` bytes from `ptr` to stdout without buffering, then flush. */
void term_write(const unsigned char *ptr, int len) {
    if (len <= 0) return;
    fwrite(ptr, 1, (size_t)len, stdout);
    fflush(stdout);
}