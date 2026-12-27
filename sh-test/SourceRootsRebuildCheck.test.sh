#!/usr/bin/env bash
## Offline check: --make-rebuild-namespace-roots syncs .local/roots/*.distro-namespace with source/*/repository.inf, whatever
## input tier the caller selected. Red: a caller on the cached tier (MDSC_SOURCE = the source cache) sent the recovery into
## the cache, and cp failed on a namespace the cache does not hold.
set -u

rigHere="$( cd "$( dirname "$0" )" && pwd -P )" || exit 1
rigScript="${rigHere%/sh-test}/sh-scripts/DistroSourceTools.fn.sh"
rigOrigin="${rigHere%/myx/myx.distro-source/sh-test}"
rigWork="$( mktemp -d "$MMDAPP/.local/temp/source-roots-rebuild-check.XXXXXX" )" || exit 1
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
mkdir -p "$rigApp/.local/roots" "$rigApp/.local/source-cache/sources/kept" "$rigApp/source/kept" "$rigApp/source/lost" "$rigApp/source/fresh"
printf 'Name: kept\n' | tee "$rigApp/source/kept/repository.inf" "$rigApp/.local/source-cache/sources/kept/repository.inf" > "$rigApp/.local/roots/kept.distro-namespace"
printf 'Name: lost\n' > "$rigApp/.local/roots/lost.distro-namespace"
printf 'Name: fresh\n' > "$rigApp/source/fresh/repository.inf"

rigOut="$( MMDAPP="$rigApp" MDLT_ORIGIN="$rigOrigin" MDSC_SOURCE="$rigApp/.local/source-cache/sources" MDSC_INMODE=cached \
	bash "$rigScript" --make-rebuild-namespace-roots 2>&1 )"
rigStatus=$?
rigCheck 'the rebuild passes on the cached tier' "$rigStatus" 0
rigCheck 'no copy fails' "$( printf '%s\n' "$rigOut" | grep -c 'cp:' || : )" 0
rigCheck 'a root whose source folder lost its repository.inf restores it there' "$( cat "$rigApp/source/lost/repository.inf" 2>/dev/null )" 'Name: lost'
rigCheck 'a source namespace with no root gets one' "$( cat "$rigApp/.local/roots/fresh.distro-namespace" 2>/dev/null )" 'Name: fresh'
rigCheck 'the source cache is not written' "$( cd "$rigApp/.local/source-cache/sources" && find . -type f | sort | tr '\n' ' ' )" './kept/repository.inf '

[ "$rigFail" -eq 0 ] || { printf '⛔ SOURCE ROOTS REBUILD CHECK FAILED: %d of %d\n' "$rigFail" "$(( rigPass + rigFail ))" ; exit 1 ; }
printf 'SOURCE_ROOTS_REBUILD: OK (%d checks, offline)\n' "$rigPass"
