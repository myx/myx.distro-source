#!/usr/bin/env bash
## Offline check: the dependency-index builder always builds. With the Java path chosen and javac there it calls the Java
## command. Otherwise it calls the awk build of the sequence index, and that build's failure is the builder's failure.
## The builder is sourced with stand-ins. PATH is one folder, so no host javac and no real tool is reached.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigBuilder="${rigHere%/sh-test}/builders/source-process/2300-dependency-index.sh"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/dependency-index-no-java-check.XXXXXX" )" || exit 1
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
	printf '#!/bin/sh\necho "awk $*" >> "$RIG_CALLS"\nexit "$RIG_AWK_STATUS"\n' > "$rigFolder/ListDistroSequence.fn.sh"
done
chmod 755 "$rigWork/with-javac/javac" "$rigWork/with-javac/ListDistroSequence.fn.sh" "$rigWork/bare/ListDistroSequence.fn.sh"

## rigRun <path folder> <MDSC_JAVAC value> <status of the Java stand-in> <status of the awk stand-in>: sets rigResult to "<status>:<calls in order>:<error lines>"
rigRun(){
	local rigStatus=0 rigLine rigCalls="" rigErrors=0
	: > "$rigWork/calls"
	(
		PATH="$1"
		MDSC_JAVAC="$2"
		MDSC_DETAIL=""
		export RIG_CALLS="$rigWork/calls" RIG_AWK_STATUS="$4"
		Require(){ : ; }
		DistroSourceCommand(){ echo java >> "$rigWork/calls" ; return "$rigJavaStatus" ; }
		rigJavaStatus="$3"
		. "$rigBuilder"
	) > /dev/null 2> "$rigWork/err" || rigStatus=$?
	while IFS= read -r rigLine ; do rigCalls="$rigCalls$rigLine;" ; done < "$rigWork/calls"
	while IFS= read -r rigLine ; do case "$rigLine" in *ERROR*) rigErrors=$(( rigErrors + 1 )) ;; esac ; done < "$rigWork/err"
	rigResult="$rigStatus:$rigCalls:$rigErrors"
}

rigRun "$rigWork/bare" "" 0 0
rigCheck "no javac, the Java path not chosen: the awk build runs, and no error is printed" "$rigResult" "0:awk --all;:0"
rigRun "$rigWork/with-javac" "" 0 0
rigCheck "javac there, the Java path not chosen: the awk build runs, Java does not" "$rigResult" "0:awk --all;:0"
rigRun "$rigWork/bare" "javac" 0 0
rigCheck "the Java path chosen, no javac: the awk build runs, as the stage runners do" "$rigResult" "0:awk --all;:0"
rigRun "$rigWork/with-javac" "javac" 0 0
rigCheck "the Java path chosen and javac there: Java runs, the awk build does not" "$rigResult" "0:java;:0"
rigRun "$rigWork/with-javac" "javac" 3 0
rigCheck "the Java command fails: its failure is the builder's" "${rigResult%%:*}" "3"
rigRun "$rigWork/bare" "" 0 4
rigCheck "the awk build fails: its failure is the builder's, never a quiet zero" "${rigResult%%:*}" "4"

echo "DEPENDENCY_INDEX_NO_JAVA: $rigPass passed, $rigFail failed"
[ "$rigFail" -eq 0 ]
