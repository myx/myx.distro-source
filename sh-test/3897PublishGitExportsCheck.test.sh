#!/usr/bin/env bash
## Offline check of the git export publisher. A bare repository in the rig stands for the remote,
## MMDAPP is a scratch tree, and the builder's dispatch tail is cut off so no Distro call runs.
## Rows: a first run pushes one commit holding the export path; unchanged bytes push nothing and
## say so; one changed byte pushes one commit; a refused push is a failure; a path that leaves the
## export root is refused.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigBuilder="${RIG_BUILDER:-${rigHere%/sh-test}/builders/image-prepare/3897-publish-git-exports.sh}"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/publish-git-exports-check.XXXXXX" )" || exit 1
trap 'rm -rf -- "$rigWork"' EXIT

rigRefuse(){ echo "⛔ ERROR: $1 -- refusing to report a result" >&2 ; exit 1 ; }
[ -f "$rigBuilder" ] || rigRefuse "no builder at $rigBuilder"
grep -q 'PublishGitExport' "$rigBuilder" || rigRefuse "builder defines no PublishGitExport"

sed -e '/^Require ListDistroProvides/,$d' "$rigBuilder" > "$rigWork/builder.sh"
bash -n "$rigWork/builder.sh" || rigRefuse "the builder's function body does not parse"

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

export MMDAPP="$rigWork/app"
export HOME="$rigWork/home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=rig GIT_AUTHOR_EMAIL=rig@example.invalid
export GIT_COMMITTER_NAME=rig GIT_COMMITTER_EMAIL=rig@example.invalid
rigRemote="$rigWork/remote.git"
rigPath="forge.example.invalid/org/repo/main/www-root/lib"
rigExport="$MMDAPP/.local/output-cache/export/$rigPath"
mkdir -p "$HOME" "$rigExport"

git init -q --bare "$rigRemote" || rigRefuse "no bare repository"
git init -q "$rigWork/seed" || rigRefuse "no seed repository"
git -C "$rigWork/seed" commit -q --allow-empty -m seed || rigRefuse "no seed commit"
git -C "$rigWork/seed" push -q "$rigRemote" HEAD:main || rigRefuse "the remote took no seed commit"

# shellcheck disable=SC1091
. "$rigWork/builder.sh"

rigCommits(){ git -C "$rigRemote" rev-list --count main ; }
rigRun(){ PublishGitExport rig/project "$rigPath" "$rigRemote" main 2> "$rigWork/run.err" ; rigRc=$? ; }

printf 'one\n' > "$rigExport/a.txt"
rigRun
rigCheck "first run returns 0" "$rigRc" "0"
rigCheck "first run pushes one commit" "$( rigCommits )" "2"
rigCheck "the commit holds the export path" "$( git -C "$rigRemote" show main:www-root/lib/a.txt )" "one"

rigRun
rigCheck "unchanged bytes push nothing" "$( rigCommits )" "2"
rigCheck "and the run says so" "$( grep -c 'already current, nothing published' "$rigWork/run.err" )" "1"

printf 'two\n' > "$rigExport/a.txt"
rigRun
rigCheck "one changed byte pushes one commit" "$( rigCommits )" "3"

printf '#!/bin/sh\nexit 1\n' > "$rigRemote/hooks/pre-receive"
chmod +x "$rigRemote/hooks/pre-receive"
printf 'three\n' > "$rigExport/a.txt"
rigRun
rigCheck "a refused push is a failure" "$rigRc" "1"
rigCheck "and is never read as nothing to publish" "$( grep -c 'not pushed' "$rigWork/run.err" )" "1"

PublishGitExport rig/project "../$rigPath" "$rigRemote" main 2> "$rigWork/run.err"
rigCheck "a path that leaves the export root is refused" "$?" "1"
rigCheck "and the refusal names it" "$( grep -c 'leaves the export root' "$rigWork/run.err" )" "1"

printf '\n%s passed, %s failed\n' "$rigPass" "$rigFail"
[ "$rigFail" = 0 ]
