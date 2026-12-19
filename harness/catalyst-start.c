#include <fcntl.h>
#include <stdlib.h>
#include <sys/file.h>
#include <unistd.h>

// Do not finish before the launcher subscribes to the Darwin process exit event.
__attribute__((constructor)) static void waitForLauncher(void) {
    const char *path = getenv("RETRINE_LAUNCH_GATE");
    if (!path) return;
    int fd = open(path, O_RDONLY);
    char ready;
    if (fd < 0 || flock(fd, LOCK_SH) || read(fd, &ready, 1) != 1 || ready != '1') _exit(1);
    close(fd);
}
