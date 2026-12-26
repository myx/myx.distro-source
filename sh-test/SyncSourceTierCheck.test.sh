#!/usr/bin/env bash
## Offline check: the source sync reads the source tree whatever input tier the caller selected.
## A scratch workspace holds a source tree and a stale cache naming one project the source no
## longer has. The sync is run with the cached tier selected, as a build or deploy step leaves it.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigScript="${rigHere%/sh-test}/sh-scripts/DistroSourcePrepare.fn.sh"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/sync-source-tier-check.XXXXXX" )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT

[ -f "$rigScript" ] || { echo "⛔ ERROR: no script at $rigScript -- refusing to report a result" >&2 ; exit 1 ; }

rigPass=0
rigFail=0
rigCheck(){
	if [ "$2" = "$3" ] ; then
		rigPass=$(( rigPass + 1 ))
		printf '  PASS  %s\n' "$1"
	else
		rigFail=$(( rigFail + 1 ))
		printf '  FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$3" "$2"
	fi
}

rigApp="$rigWork/app"
rigCache="$rigApp/.local/source-cache/sources"
mkdir -p "$rigApp/source/ns/kept" "$rigCache/ns/kept" "$rigCache/ns/absent"
printf 'Name: ns\n' > "$rigApp/source/ns/repository.inf"
printf 'Name: ns\n' > "$rigCache/ns/repository.inf"
printf 'Name: ns/kept\n' > "$rigApp/source/ns/kept/project.inf"
printf 'Name: ns/kept\n' > "$rigCache/ns/kept/project.inf"
printf 'Name: ns/absent\n' > "$rigCache/ns/absent/project.inf"
printf 'new content\n' > "$rigApp/source/ns/kept/added.txt"

rigRun(){
	MMDAPP="$rigApp" MDSC_SOURCE="$rigCache" MDSC_INMODE=source MDSC_OPTION=--distro-from-output \
		bash "$rigScript" "$1" 2>&1
}

rigScan="$( rigRun --scan-source-changes )"
rigCheck 'the scan reports the added file' "$( printf '%s\n' "$rigScan" | grep -c 'ns/kept/added.txt' )" 1
rigCheck 'the scan names no removed project' "$( printf '%s\n' "$rigScan" | grep -c 'ns/absent' )" 0

rigSync="$( rigRun --sync-cached-from-source )"
rigCheck 'the sync copies the added file' "$( cat "$rigCache/ns/kept/added.txt" 2>/dev/null )" 'new content'
rigCheck 'the sync marks the project changed' "$( cat "$rigApp/.local/source-cache/new-changed.index.txt" 2>/dev/null )" 'ns/kept'


mkdir -p "$rigWork/bin"
printf "#!/bin/sh\nexit 23\n" > "$rigWork/bin/rsync"
chmod +x "$rigWork/bin/rsync"
rigFailed="$( PATH="$rigWork/bin:$PATH" rigRun --sync-cached-from-source )"
rigStatus=$?
rigCheck "a failed copy fails the sync" "$( [ "$rigStatus" -ne 0 ] && echo failed || echo passed )" failed
rigCheck "a failed copy is reported" "$( printf "%s\n" "$rigFailed" | grep -c "source sync failed" )" 1


echo
echo "$rigPass passed, $rigFail failed"
[ "$rigFail" -eq 0 ] || { printf '%s\n' "$rigScan" "$rigSync" | tail -20 ; exit 1 ; }
