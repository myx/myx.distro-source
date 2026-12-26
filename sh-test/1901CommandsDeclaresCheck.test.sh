#!/usr/bin/env bash
## Behavioural check on the commands index builder's reading of a `custom-commands-path:` declares row.
## It runs the real builder, with a rig `Distro` printing one row:
##   - a plain row names its project and its command in the index;
##   - a row holding a space cannot be read apart, so the builder names it loudly, lists it as a build
##     problem, skips it and indexes the other rows.
set -u
: "${MMDAPP:?⛔ ERROR: MMDAPP is not set}"
rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigBuilder="${rigHere%/sh-test}/builders/source-prepare/1901-make-commands-no-delete.sh"
rigRefuse(){ echo "⛔ ERROR: $1 -- refusing to report a result" >&2 ; exit 1 ; }
[ -f "$rigBuilder" ] || rigRefuse "no builder at $rigBuilder"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/commands-declares-check.XXXXXX" )" || exit 1
rigWork="$( cd "$rigWork" && pwd -P )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT

rigPassCount=0 rigFailCount=0
rigAssert(){ ## what is asserted, got, want
	if [ "$2" = "$3" ] ; then
		printf '  PASS  %s\n' "$1" ; rigPassCount=$(( rigPassCount + 1 ))
	else
		printf '  FAIL  %s\n        got:  %s\n        want: %s\n' "$1" "$2" "$3" ; rigFailCount=$(( rigFailCount + 1 ))
	fi
}

rigWs="$rigWork/ws"
mkdir -p "$rigWs/.local" "$rigWs/source/rig/plain/sh-scripts" || exit 1
printf '#!/usr/bin/env bash\necho RIG-HELLO-RAN\n' > "$rigWs/source/rig/plain/sh-scripts/Hello.fn.sh"
chmod 755 "$rigWs/source/rig/plain/sh-scripts/Hello.fn.sh"
rigPlainDir="$rigWs/source/rig/plain/sh-scripts"

## Run the builder with one row from a Distro stand-in; its rc is the builder's, stderr in $rigWork/err.
rigRun(){ ## row
	rm -f "$rigWork/err" "$rigWork/out" "$rigWork/problems"
	RIG_PROBLEMS="$rigWork/problems" RIG_ROW_VALUE="$1" MMDAPP="$rigWs" bash -c '
		Distro(){ case "$1 $2" in "DistroBuildProblems --add") echo "$5 $6" | tee -a "$RIG_PROBLEMS" ;; DistroBuildProblems*) ;; *) printf "%s\n" "$RIG_ROW_VALUE" ;; esac ; }
		. "$1"
	' rig "$rigBuilder" > "$rigWork/out" 2> "$rigWork/err"
}
rigIndex(){ cat "$rigWs/.local/distro-commands.txt" 2> /dev/null ; }
rigTmpLeft(){ ls "$rigWs/.local"/distro-commands.txt.*.tmp 2> /dev/null | grep -c . || : ; }

echo "-- 1. a plain row names its command in the index --"
printf 'ODD PREVIOUS INDEX\n' > "$rigWs/.local/distro-commands.txt"
rigRun 'rig/plain sh-scripts'
rigAssert "the plain row finishes rc 0"                         "$?" "0"
rigAssert "the index names the plain row's command"            "$( rigIndex )" "rig/plain Hello $rigPlainDir"
rigAssert "the plain row leaves no temp file"                  "$( rigTmpLeft )" "0"

echo "-- 2. a row holding a space is listed and skipped --"
printf 'ODD PREVIOUS INDEX\n' > "$rigWs/.local/distro-commands.txt"
rigRun $'my myproj /commands dir\nrig/plain sh-scripts'
rigAssert "the build goes on, rc 0"                            "$?" "0"
rigAssert "and the message names the space"                    "$( grep -c 'holds a space' "$rigWork/err" || : )" "1"
rigAssert "and lists the row's project as a problem"           "$( cat "$rigWork/problems" 2> /dev/null )" "my myproj"
rigAssert "and indexes the other rows, and nothing else"       "$( rigIndex )" "rig/plain Hello $rigPlainDir"
rigAssert "and leaves no temp file behind"                     "$( rigTmpLeft )" "0"

if [ "$rigFailCount" -ne 0 ] ; then
	echo "⛔ 1901 COMMANDS DECLARES CHECK FAILED: $rigFailCount of $(( rigPassCount + rigFailCount )) assertion(s)" >&2 ; exit 1
fi
printf '1901_COMMANDS_DECLARES: OK (%d assertions, offline)\n' "$rigPassCount"
