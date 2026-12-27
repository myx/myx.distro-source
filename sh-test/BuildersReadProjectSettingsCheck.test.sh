#!/usr/bin/env bash
## Offline check that a builder in image-prepare reads a project setting, run rather than read.
## Nothing is built and nothing outside the rig is written: the project index is a stand-in, and
## the builder runs against a scratch workspace with its own Distro and DistroSystemContext.
## What the rows establish, one per statement of S26.1 step one:
##   - a project that requires a second one reads the value the second one set;
##   - a nearer project's value overrides the farther one's;
##   - an unset name reads empty and is reported, never defaulted.
## A control row fails the whole check when no builder in image-prepare reads a setting at all.
## The rows drive the builder through its own entry (its dispatch tail) with a stand-in Distro
## that names the project the row reads for, since the reader works from MDSC_PRJ_NAME.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigBuildersDir="${RIG_BUILDERS_DIR:-${rigHere%/sh-test}/builders/image-prepare}"
rigMdltOrigin="${RIG_MDLT_ORIGIN:-${MDLT_ORIGIN:-$MMDAPP/.local}}"

rigWork="$( mktemp -d "$MMDAPP/.local/temp/builders-read-project-settings.XXXXXX" )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT
rigWs="$rigWork/ws"
mkdir -p "$rigWs/.local" "$rigWs/source" || exit 1

rigPass=0 rigFail=0
rigCheck(){
	if [ "$2" = "$3" ] ; then
		rigPass=$(( rigPass + 1 ))
		printf '  PASS  %s\n' "$1"
	else
		rigFail=$(( rigFail + 1 ))
		printf '  FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$3" "$2"
	fi
}

# The one builder whose body reads a setting, found by the declaration it reads, never by a
# name the architect has not chosen yet.
rigBuilder=""
for rigCandidate in "$rigBuildersDir"/*.sh ; do
	[ -f "$rigCandidate" ] || continue
	if grep -q -- '--filter-and-cut "image-prepare:context-variable' "$rigCandidate" ; then
		if [ -n "$rigBuilder" ] ; then
			printf '  FAIL  exactly one builder reads a setting\n        expected: one\n        actual:   %s and %s\n' "$( basename "$rigBuilder" )" "$( basename "$rigCandidate" )"
			rigFail=$(( rigFail + 1 ))
		fi
		rigBuilder="$rigCandidate"
	fi
done

printf '\n== a builder in image-prepare reads a setting ==\n'
if [ -z "$rigBuilder" ] ; then
	rigFail=$(( rigFail + 1 ))
	printf '  FAIL  a builder in image-prepare reads a setting\n        expected: one builder whose body references image-prepare:context-variable\n        actual:   none -- no builder reads any setting\n'
	printf '\nRESULT: %s passed, %s failed\n' "$rigPass" "$rigFail"
	exit 1
fi
rigPass=$(( rigPass + 1 ))
printf '  PASS  a builder in image-prepare reads a setting (%s)\n' "$( basename "$rigBuilder" )"

# The rig runs the builder whole, with the stand-ins in the .rig.sh file beside this
# test: a fake Distro naming the row's project, and a fake DistroSystemContext answering
# the row's merged-provides rows. Nothing outside the rig is touched.
rigRun(){
	local rigProject="$1" rigRows="$2"
	(
		set +eu
		export RIG_PROJECT="$rigProject" RIG_ROWS="$rigRows" RIG_BUILDER="$rigBuilder"
		export MMDAPP="$rigWs" MDLT_ORIGIN="$rigMdltOrigin" MDSC_DETAIL=""
		. "$rigHere/BuildersReadProjectSettingsCheck.rig.sh"
	)
}
rigValue(){
	# the line is shell text, so the shell reads it
	( unset NAME ; eval "$1" ; printf '%s\n' "${NAME-<unset>}" )
}
rigReadValue(){
	rigValue "$( rigRun "$1" "$2" )"
}
rigReportsName(){
	if rigRun "$1" "$2" | grep -q -E '^(export )?NAME=' ; then
		echo yes
	else
		echo no
	fi
}

# Merged provides rows of the selected project, in build-sequence order: <seq> <project> <provideValue>.
rigRow1='seq0 base image-prepare:context-variable:NAME:re-set:host:8443'
rigRow2='seq0 base image-prepare:context-variable:NAME:re-set:host:8443
seq1 near image-prepare:context-variable:NAME:re-set:other:1'

printf '\n== a required project'\''s value is read ==\n'
rigCheck "a builder reads the value a required project set" "$( rigReadValue app "$rigRow1" )" "host:8443"

printf '\n== a nearer project overrides ==\n'
rigCheck "the nearer project's value wins" "$( rigReadValue app "$rigRow2" )" "other:1"

printf '\n== an unset name is empty and reported ==\n'
rigCheck "an unset name reads empty, not a default" "$( rigReadValue app "" )" ""
rigCheck "an unset name is reported, not skipped" "$( rigReportsName app "" )" "yes"

printf '\nRESULT: %s passed, %s failed\n' "$rigPass" "$rigFail"
[ "$rigFail" -eq 0 ] || exit 1
