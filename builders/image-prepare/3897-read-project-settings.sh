#!/bin/bash
# ^^^ for syntax checking in the editor only

# Print the NAME setting of each changed project as `export NAME=value`.

type DistroSource >/dev/null 2>&1 || \
	. "${MDLT_ORIGIN:?}/myx/myx.distro-source/sh-lib/lib.distro-source.include"

Distro ListDistroProvides --select-changed --filter-and-cut "image-prepare:context-variable:NAME" \
| while read -r projectName _ ; do
	# a setting that was removed is named on stderr, and prints empty
	printf 'export NAME=%q\n' "$( DistroSourceProjectSetting "$projectName" NAME )"
done
