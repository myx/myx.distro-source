#!/usr/bin/env bash
## Offline check: --unregister-namespace-root exits 0 once the root is gone, and for an unknown root.
## Red: it ran on into the dispatch loop's invalid-option arm and exited 1.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigScript="${rigHere%/sh-test}/sh-scripts/DistroSourceTools.fn.sh"
rigOrigin="${rigHere%/myx/myx.distro-source/sh-test}"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/source-roots-unregister-check.XXXXXX" )" || exit 1
## The workspace file step writes README files it locks, so the lock goes before the folder does.
trap 'chflags -R nouchg "$rigWork" 2> /dev/null ; rm -rf -- "$rigWork"' EXIT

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
mkdir -p "$rigApp/.local/roots" "$rigApp/source/single"
printf 'Name: single\n' | tee "$rigApp/source/single/repository.inf" > "$rigApp/.local/roots/single.distro-namespace"

## --batch keeps the workspace file rebuild out of the rig.
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --unregister-namespace-root single --batch >/dev/null 2>&1
rigCheck 'a registered root unregisters with status 0' "$?" 0
rigCheck 'its root file is gone' "$( cd "$rigApp/.local/roots" && ls )" ''
rigCheck 'its source repository.inf is gone' "$( ls "$rigApp/source/single" )" ''
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --unregister-namespace-root absent --batch >/dev/null 2>&1
rigCheck 'an unknown root gives a warning and status 0' "$?" 0

## One call takes several operations: the arm goes on to the next one, after a known and after an unknown root.
for rigName in first second ; do
	mkdir -p "$rigApp/source/$rigName"
	printf 'Name: %s\n' "$rigName" | tee "$rigApp/source/$rigName/repository.inf" > "$rigApp/.local/roots/$rigName.distro-namespace"
done
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --unregister-namespace-root first --batch --unregister-namespace-root absent --batch --unregister-namespace-root second --batch >/dev/null 2>&1
rigCheck 'several operations in one call end with status 0' "$?" 0
rigCheck 'every one of them ran' "$( cd "$rigApp/.local/roots" && ls )" ''
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root third href-third --batch --register-namespace-root fourth href-fourth --batch >/dev/null 2>&1
rigCheck 'two registrations in one call end with status 0' "$?" 0
rigCheck 'both are registered' "$( cd "$rigApp/.local/roots" && ls | tr '\n' ' ' )" 'fourth.distro-namespace third.distro-namespace '

## A chain whose last registration changes nothing still ends well, and the one before it ran.
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root fifth href-fifth --batch --register-namespace-root third href-third --batch >/dev/null 2>&1
rigCheck 'a chain whose last registration changes nothing ends with status 0' "$?" 0
rigCheck 'the registration before it ran' "$( [ -f "$rigApp/.local/roots/fifth.distro-namespace" ] && echo registered || echo absent )" registered

## --batch belongs to its own operation: a chain of batch registrations writes no workspace file, and one without it does.
rigCheck 'control: no workspace file stands after the batch registrations' "$( [ -f "$rigApp/app.code-workspace" ] && echo written || echo absent )" absent
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root sixth href-sixth --batch --register-namespace-root seventh href-seventh >/dev/null 2>&1
rigCheck 'a batch registration followed by a plain one ends with status 0' "$?" 0
rigCheck 'the plain one rebuilt the workspace file' "$( [ -f "$rigApp/app.code-workspace" ] && echo written || echo absent )" written
rigCheck 'and both of that chain are registered' "$( [ -f "$rigApp/.local/roots/sixth.distro-namespace" ] && [ -f "$rigApp/.local/roots/seventh.distro-namespace" ] && echo registered || echo absent )" registered

## An operation never takes the next option as its own argument.
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root eighth --register-namespace-root ninth href-ninth --batch >/dev/null 2>&1
rigCheck 'a registration whose address is the next option is refused' "$?" 1
rigCheck 'and it registered nothing' "$( [ -f "$rigApp/.local/roots/eighth.distro-namespace" ] || [ -f "$rigApp/.local/roots/ninth.distro-namespace" ] && echo registered || echo absent )" absent
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root --batch href-tenth >/dev/null 2>&1
rigCheck 'a registration whose name is an option is refused' "$?" 1
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --unregister-namespace-root --unregister-namespace-root third --batch >/dev/null 2>&1
rigCheck 'an unregistration whose name is the next option is refused' "$?" 1
rigCheck 'and the root named after it still stands' "$( [ -f "$rigApp/.local/roots/third.distro-namespace" ] && echo registered || echo absent )" registered
MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" bash "$rigScript" --register-namespace-root eleventh --not-set --batch >/dev/null 2>&1
rigCheck 'control: the address --not-set is taken' "$?" 0

[ "$rigFail" -eq 0 ] || { printf '⛔ SOURCE ROOTS UNREGISTER CHECK FAILED: %d of %d\n' "$rigFail" "$(( rigPass + rigFail ))" ; exit 1 ; }
printf 'SOURCE_ROOTS_UNREGISTER: OK (%d checks, offline)\n' "$rigPass"
