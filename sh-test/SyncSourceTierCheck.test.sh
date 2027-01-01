#!/usr/bin/env bash
## Offline check: the source sync copies a change into the cache, and fails when the copy fails.
## A scratch workspace holds a source tree and an older cache. The sync runs on the source tier.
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
mkdir -p "$rigApp/source/ns/kept" "$rigCache/ns/kept"
printf 'Name: ns\n' > "$rigApp/source/ns/repository.inf"
printf 'Name: ns\n' > "$rigCache/ns/repository.inf"
printf 'Name: ns/kept\n' > "$rigApp/source/ns/kept/project.inf"
printf 'Name: ns/kept\n' > "$rigCache/ns/kept/project.inf"
printf 'new content\n' > "$rigApp/source/ns/kept/added.txt"

rigRun(){
	MMDAPP="$rigApp" MDSC_SOURCE="$rigApp/source" MDSC_INMODE=source MDSC_OPTION=--distro-from-source \
		bash "$rigScript" "$1" 2>&1
}

rigSync="$( rigRun --sync-cached-from-source )"
rigStatus=$?
rigCheck 'a good copy passes' "$rigStatus" 0
rigCheck 'the sync copies the added file' "$( cat "$rigCache/ns/kept/added.txt" 2>/dev/null )" 'new content'
rigCheck 'the sync marks the project changed' "$( cat "$rigApp/.local/source-cache/new-changed.index.txt" 2>/dev/null )" 'ns/kept'

rm -f "$rigApp/source/ns/kept/added.txt"
rigRun --sync-cached-from-source > /dev/null
rigCheck 'a removal marks the project changed' "$( cat "$rigApp/.local/source-cache/new-changed.index.txt" 2>/dev/null )" 'ns/kept'
rigCheck 'and the cache no longer holds the removed file' "$( [ -e "$rigCache/ns/kept/added.txt" ] && echo yes || echo no )" 'no'

mkdir -p "$rigApp/source/ns/gone"
printf 'Name: ns/gone\n' > "$rigApp/source/ns/gone/project.inf"
rigRun --sync-cached-from-source > /dev/null
rigCheck 'a new project reaches the all-projects index' "$( grep -Fxc 'ns/gone' "$rigApp/.local/source-cache/all-projects.index.txt" 2>/dev/null )" 1
rm -rf "$rigApp/source/ns/gone"
rigRun --sync-cached-from-source > /dev/null
rigCheck 'a removed project leaves the all-projects index' "$( grep -Fxc 'ns/gone' "$rigApp/.local/source-cache/all-projects.index.txt" 2>/dev/null )" 0

mkdir -p "$rigCache/ns/removed"
printf 'Name: ns/removed\n' > "$rigCache/ns/removed/project.inf"
printf 'late\n' > "$rigApp/source/ns/kept/late.txt"
rigCached="$( MMDAPP="$rigApp" MDSC_SOURCE="$rigCache" MDSC_INMODE=source MDSC_OPTION=--distro-from-cached bash "$rigScript" --sync-cached-from-source 2>&1 )"
rigStatus=$?
rigCheck 'a cached selection passes with a project removed from source' "$rigStatus" 0
rigCheck 'and still copies the added file' "$( cat "$rigCache/ns/kept/late.txt" 2>/dev/null )" 'late'

mkdir -p "$rigWork/bin"
printf "#!/bin/sh\nexit 23\n" > "$rigWork/bin/rsync"
chmod +x "$rigWork/bin/rsync"
rigFailed="$( PATH="$rigWork/bin:$PATH" rigRun --sync-cached-from-source )"
rigStatus=$?
rigCheck "a failed copy fails the sync" "$( [ "$rigStatus" -ne 0 ] && echo failed || echo passed )" failed
rigCheck "a failed copy is reported" "$( printf "%s\n" "$rigFailed" | grep -c "source sync failed" )" 1
rm -f "$rigWork/bin/rsync"

rigListFile="$rigApp/.local/source-cache/all-projects.index.txt"
printf 'ns/kept\nns/other\n' > "$rigListFile"
printf 'again\n' > "$rigApp/source/ns/kept/again.txt"
rigScanned="$( Parallel(){ cat > /dev/null ; echo ns/kept ; return 123 ; } ; export -f Parallel ; rigRun --sync-cached-from-source )"
rigStatus=$?
rigCheck 'a failed project scan fails the sync' "$( [ "$rigStatus" -ne 0 ] && echo failed || echo passed )" failed
rigCheck 'a failed project scan keeps the project list' "$( tr '\n' ' ' < "$rigListFile" )" 'ns/kept ns/other '

# a folder where a list file belongs stops the run half way
rm -f "$rigApp/.local/source-cache/new-changed.index.txt"
mkdir "$rigApp/.local/source-cache/new-changed.index.txt"
printf 'more\n' > "$rigApp/source/ns/kept/more.txt"
rm -f "$rigApp/.local/temp/"*
rigRun --sync-cached-from-source > /dev/null
rigCheck 'a stopped run leaves no pipe file' "$( find "$rigApp/.local/temp" -name 'scan-source-changes.fifo*' | wc -l | tr -d ' ' )" 0

echo
echo "$rigPass passed, $rigFail failed"
[ "$rigFail" -eq 0 ] || { printf '%s\n' "$rigSync" "${rigFailed:-}" | tail -20 ; exit 1 ; }
