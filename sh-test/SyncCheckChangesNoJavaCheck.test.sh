#!/usr/bin/env bash
## Offline check: the check-changes builder always does its work. With the Java path chosen and javac there it calls the
## Java command. Otherwise it reads the provides with the awk parsers, and that read's failure is the builder's failure.
## A workspace with a missing provider stops the Java command, so a host that has javac must not take that path unasked.
## The builder is sourced with stand-ins. PATH is one folder, so no host javac and no real tool is reached.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigBuilder="${rigHere%/sh-test}/builders/source-process/2200-sync-cached-check-changes.sh"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/sync-check-changes-no-java-check.XXXXXX" )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT

[ -f "$rigBuilder" ] || { echo "⛔ ERROR: no builder at $rigBuilder -- refusing to report a result" >&2 ; exit 1 ; }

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

mkdir -p "$rigWork/with-javac" "$rigWork/bare"
printf '#!/bin/sh\nexit 0\n' > "$rigWork/with-javac/javac"
for rigFolder in "$rigWork/with-javac" "$rigWork/bare" ; do
	printf '#!/bin/sh\necho "awk $*" >> "$RIG_CALLS"\nexit "$RIG_AWK_STATUS"\n' > "$rigFolder/ListDistroProvides.fn.sh"
	ln -s "$( command -v mkdir )" "$rigFolder/mkdir"
done
chmod 755 "$rigWork/with-javac/javac" "$rigWork/with-javac/ListDistroProvides.fn.sh" "$rigWork/bare/ListDistroProvides.fn.sh"

## rigRun <path folder> <MDSC_JAVAC value> <status of the Java stand-in> <status of the awk stand-in>: sets rigResult to "<status>:<calls in order>:<error lines>"
rigRun(){
	local rigStatus=0 rigLine rigCalls="" rigErrors=0
	: > "$rigWork/calls"
	(
		PATH="$1"
		MDSC_JAVAC="$2"
		MDSC_DETAIL=""
		MDSC_OUTPUT="$rigWork/output"
		export RIG_CALLS="$rigWork/calls" RIG_AWK_STATUS="$4"
		Distro(){ echo java >> "$rigWork/calls" ; return "$rigJavaStatus" ; }
		rigJavaStatus="$3"
		. "$rigBuilder"
	) > /dev/null 2> "$rigWork/err" || rigStatus=$?
	while IFS= read -r rigLine ; do rigCalls="$rigCalls$rigLine;" ; done < "$rigWork/calls"
	while IFS= read -r rigLine ; do case "$rigLine" in *ERROR*) rigErrors=$(( rigErrors + 1 )) ;; esac ; done < "$rigWork/err"
	rigResult="$rigStatus:$rigCalls:$rigErrors"
}

rigRun "$rigWork/bare" "" 0 0
rigCheck "no javac, the Java path not chosen: the awk read runs, and no error is printed" "$rigResult" "0:awk --all-provides;:0"
rigRun "$rigWork/with-javac" "" 0 0
rigCheck "javac there, the Java path not chosen: the awk read runs, Java does not" "$rigResult" "0:awk --all-provides;:0"
rigRun "$rigWork/bare" "javac" 0 0
rigCheck "the Java path chosen, no javac: the awk read runs, as the stage runners do" "$rigResult" "0:awk --all-provides;:0"
rigRun "$rigWork/with-javac" "javac" 0 0
rigCheck "the Java path chosen and javac there: Java runs, the awk read does not" "$rigResult" "0:java;:0"
rigRun "$rigWork/with-javac" "javac" 3 0
rigCheck "the Java command fails: its failure is the builder's" "${rigResult%%:*}" "3"
rigRun "$rigWork/bare" "" 0 4
rigCheck "the awk read fails: its failure is the builder's, never a quiet zero" "${rigResult%%:*}" "4"
rigCheck "the output distro folder is made on every path" "$( [ -d "$rigWork/output/distro" ] && echo made || echo absent )" "made"

echo "SYNC_CHECK_CHANGES_NO_JAVA: $rigPass passed, $rigFail failed"
[ "$rigFail" -eq 0 ]
