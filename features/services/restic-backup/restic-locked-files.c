/*
 * restic-locked-files: reads paths from stdin, one per line, and succeeds
 * only if macOS keeps every one of them encrypted while the screen is
 * locked. Otherwise it names the first that isn't and exits 1.
 *
 * _darwin.nix uses it to tell files restic couldn't read because the Mac
 * was locked from real failures. It reads each file's data protection class
 * with getattrlist, which works while the file itself can't be opened.
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/vnode.h>
#include <unistd.h>

/* From XNU's sys/cprotect.h, which the SDK leaves out */
enum {
	CLASS_A = 1,  /* readable only while unlocked */
	CLASS_B = 2,  /* the same, but a file already open stays readable */
	CLASS_CX = 7, /* like A, but locks a little later */
};

int main(void)
{
	char *path = NULL;
	size_t size = 0;
	ssize_t len;
	int count = 0;

	while ((len = getline(&path, &size, stdin)) > 0) {
		if (path[len - 1] == '\n')
			path[len - 1] = '\0';
		count++;

		struct attrlist want = {
			.bitmapcount = ATTR_BIT_MAP_COUNT,
			.commonattr = ATTR_CMN_OBJTYPE | ATTR_CMN_DATA_PROTECT_FLAGS,
		};
		struct {
			uint32_t length;
			fsobj_type_t type;
			uint32_t class;
		} __attribute__((aligned(4), packed)) got = { 0 };

		if (getattrlist(path, &want, &got, sizeof(got), FSOPT_NOFOLLOW) != 0) {
			/* Deleted since restic tried it: nothing left to back up */
			if (errno == ENOENT)
				continue;
			printf("%s: %s\n", path, strerror(errno));
			return 1;
		}
		if (got.type != VREG ||
		    (got.class != CLASS_A && got.class != CLASS_B && got.class != CLASS_CX)) {
			printf("%s: not a file that locks with the screen\n", path);
			return 1;
		}
	}
	return count > 0 ? 0 : 1;
}
