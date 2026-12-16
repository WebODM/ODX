// ODX.app: opens a Terminal window running the ODX console.

#include <mach-o/dyld.h>
#include <libgen.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    char exe[PATH_MAX], real_exe[PATH_MAX], console[PATH_MAX], real_console[PATH_MAX], command[PATH_MAX];
    uint32_t size = sizeof(exe);

    // .../ODX.app/Contents/MacOS/ODX --> .../ODX.app/Contents/Resources/ODX/console.sh
    if (_NSGetExecutablePath(exe, &size) != 0 || realpath(exe, real_exe) == NULL) return 1;
    snprintf(console, sizeof(console), "%s/../Resources/ODX/console.sh", dirname(real_exe));
    if (realpath(console, real_console) == NULL) return 1;

    const char *tmp = getenv("TMPDIR");
    snprintf(command, sizeof(command), "%s/ODX Console.command", tmp ? tmp : "/tmp");

    FILE *f = fopen(command, "w");
    if (f == NULL) return 1;
    // Single-quote the path, escaping any single quotes in it
    fputs("#!/bin/bash\nexec '", f);
    for (const char *c = real_console; *c; c++) {
        if (*c == '\'') fputs("'\\''", f);
        else fputc(*c, f);
    }
    fputs("'\n", f);
    fclose(f);
    chmod(command, 0755);

    execl("/usr/bin/open", "open", "-a", "Terminal", command, (char *)NULL);
    return 1;
}
