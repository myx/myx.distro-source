#!/usr/bin/env bash
## Behavioural check of the runner of tasks, over a scratch workspace: the four ways of a line, how a
## task ends, and what is left after each kind of kill. The cases are in SourceRunnerCheck.py.
set -u
: "${MMDAPP:?⛔ ERROR: MMDAPP is not set}"
: "${MDLT_ORIGIN:?⛔ ERROR: MDLT_ORIGIN is not set}"
rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigProgram="${rigHere%/sh-test}/sh-lib/runner/SourceRunner.py"
[ -f "$rigProgram" ] || { echo "⛔ ERROR: no program at $rigProgram -- refusing to report a result" >&2 ; exit 1 ; }
mkdir -p "$MMDAPP/.local/temp" || exit 1
rigWork="$( mktemp -d "$MMDAPP/.local/temp/source-runner-check.XXXXXX" )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT
mkdir -p "$rigWork/ws/.local" "$rigWork/ws/source" "$rigWork/scripts" || exit 1

python3 -B "$rigHere/SourceRunnerCheck.py" "$rigProgram" "${rigHere%/sh-test}/sh-scripts/DistroSourceRunner.fn.sh" "$rigWork"
