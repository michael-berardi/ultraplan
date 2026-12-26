#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

typedef struct ClackString {
    char *data;
    size_t len;
    size_t cap;
} ClackString;

static char *clack_cstr(ClackString s, char *stack_buf, size_t stack_cap) {
    if (!s.data || s.len == 0) return NULL;
    if (s.len + 1 <= stack_cap) {
        memcpy(stack_buf, s.data, s.len);
        stack_buf[s.len] = '\0';
        return stack_buf;
    }
    char *p = (char *)malloc(s.len + 1);
    if (!p) return NULL;
    memcpy(p, s.data, s.len);
    p[s.len] = '\0';
    return p;
}

void ut_umask_private(void) {
    umask(0077);
}

int32_t ut_chmod_path(ClackString path, int32_t mode) {
    char buf[1024];
    char *p = clack_cstr(path, buf, sizeof(buf));
    if (!p) return -1;
    int32_t rc = chmod(p, (mode_t)mode);
    if (p != buf) free(p);
    return rc;
}

// Acquire exclusive lockfile atomically with stale-lock recovery (> stale_ms old).
// Records owner PID inside lockfile so ut_unlock only unlinks locks owned by this process.
// Returns 1 if acquired, 0 if held by a fresh writer, -1 on unexpected error.
int32_t ut_try_lock(ClackString path, int64_t stale_ms) {
    char buf[1024];
    char *p = clack_cstr(path, buf, sizeof(buf));
    if (!p) return -1;
    int fd = open(p, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd >= 0) {
        char pidbuf[32];
        int n = snprintf(pidbuf, sizeof(pidbuf), "%ld\n", (long)getpid());
        if (n > 0) { (void)write(fd, pidbuf, (size_t)n); }
        close(fd);
        if (p != buf) free(p);
        return 1;
    }
    if (errno != EEXIST) {
        if (p != buf) free(p);
        return -1;
    }
    struct stat st;
    if (stat(p, &st) == 0) {
        (void)chmod(p, 0600);
        int64_t now_s = (int64_t)time(NULL);
        int64_t age_ms = (now_s - (int64_t)st.st_mtime) * 1000;
        if (age_ms > stale_ms) {
            // Re-verify mtime/inode before breaking stale lock
            struct stat st2;
            if (stat(p, &st2) == 0 && st2.st_ino == st.st_ino && st2.st_mtime == st.st_mtime) {
                if (S_ISDIR(st2.st_mode)) (void)rmdir(p);
                else (void)unlink(p);
            }
        }
    }
    if (p != buf) free(p);
    return 0;
}

void ut_unlock(ClackString path) {
    char buf[1024];
    char *p = clack_cstr(path, buf, sizeof(buf));
    if (!p) return;
    int fd = open(p, O_RDONLY);
    if (fd >= 0) {
        char own[32];
        ssize_t n = read(fd, own, sizeof(own) - 1);
        close(fd);
        if (n > 0) {
            own[n] = '\0';
            long owner_pid = strtol(own, NULL, 10);
            if (owner_pid == (long)getpid()) {
                (void)unlink(p);
            }
        }
    }
    if (p != buf) free(p);
}

// The update notice and its questions are for a person at a terminal only.
int32_t ut_at_terminal(void) {
    return isatty(1) && isatty(2);
}

int32_t ut_stdin_terminal(void) {
    return isatty(0) && isatty(2);
}
