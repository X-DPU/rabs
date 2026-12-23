/* fakeuid -- run a command so that it SEES a non-root uid while it keeps
 * acting on files as the caller.
 *
 * PetaLinux / Yocto refuse to work as root in several places (bitbake's
 * sanity class, the eSDK installer, ...), each with its own `uid == 0` test.
 * Instead of patching them, the command is started in a new user namespace
 * in which the caller's uid/gid are mapped to FAKEUID/FAKEGID (default 1000):
 * getuid() returns 1000, files created are still owned by the caller outside.
 * A non-root caller is passed straight through.
 *
 * Needs user namespaces: the container must run with seccomp=unconfined
 * (Docker's default profile blocks unshare(CLONE_NEWUSER)).
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void put(const char *path, const char *s)
{
    int fd = open(path, O_WRONLY);
    if (fd < 0 || write(fd, s, strlen(s)) < 0) { perror(path); exit(126); }
    close(fd);
}

int main(int argc, char **argv)
{
    if (argc < 2) { fprintf(stderr, "usage: fakeuid <command> [args...]\n"); return 2; }
    uid_t u = geteuid();
    gid_t g = getegid();
    if (u == 0) {
        const char *e;
        int fu = (e = getenv("FAKEUID")) ? atoi(e) : 1000;
        int fg = (e = getenv("FAKEGID")) ? atoi(e) : 1000;
        char b[64];
        if (unshare(CLONE_NEWUSER)) {
            perror("fakeuid: unshare(CLONE_NEWUSER) -- start the container with seccomp=unconfined");
            return 126;
        }
        put("/proc/self/setgroups", "deny");
        snprintf(b, sizeof b, "%d %d 1", fu, (int)u); put("/proc/self/uid_map", b);
        snprintf(b, sizeof b, "%d %d 1", fg, (int)g); put("/proc/self/gid_map", b);
    }
    execvp(argv[1], argv + 1);
    perror(argv[1]);
    return 127;
}
