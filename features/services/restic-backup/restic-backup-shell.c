/*
 * restic-backup-shell: runs Apple's /bin/bash with this program's
 * arguments, as a child process, and exits with its status.
 *
 * Full Disk Access is granted to this program (see _darwin.nix). macOS
 * checks the "responsible process" of whatever reads a protected file, and
 * a child spawned by this program, and everything that child starts,
 * keeps this program as its responsible process. So it spawns bash
 * rather than exec'ing it: exec would turn this process into bash, which
 * has no grant. A copy of /bin/bash can't stand in for this, as macOS's
 * launch constraints only let Apple's binaries run from where they're
 * installed.
 *
 * Root only: otherwise any program could run its own commands with this
 * program's access.
 */
#include <errno.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

int main(int argc, char *argv[])
{
	if (getuid() != 0) {
		fprintf(stderr, "restic-backup-shell: only root can run this\n");
		return 126;
	}

	char *args[argc + 1];
	args[0] = "/bin/bash";
	for (int i = 1; i < argc; i++)
		args[i] = argv[i];
	args[argc] = NULL;

	pid_t pid;
	int rc = posix_spawn(&pid, "/bin/bash", NULL, NULL, args, environ);
	if (rc != 0) {
		fprintf(stderr, "restic-backup-shell: can't start /bin/bash (error %d)\n", rc);
		return 127;
	}

	int status;
	while (waitpid(pid, &status, 0) < 0) {
		if (errno != EINTR) {
			perror("restic-backup-shell: waitpid");
			return 127;
		}
	}
	if (WIFEXITED(status))
		return WEXITSTATUS(status);
	return 128 + WTERMSIG(status);
}
