## Prepares the output tier for the builders after it: its distro folder, and a read of every provides row.
## Java does the read only where the Java path is chosen and javac is there, as in the stage runners. Otherwise the awk parsers do.
## The Java command stops on a required name with no provider, and the awk read reports it and goes on.

mkdir -p "$MDSC_OUTPUT/distro"

SyncCachedCheckChanges(){
	if [ javac = "${MDSC_JAVAC:-}" ] && command -v javac >/dev/null 2>&1 ; then
		## in a subshell: the Java launcher switches the shell to stop on the first failure
		(
			Distro DistroSourceCommand \
				-v${MDSC_DETAIL:+v} \
				--import-from-source --select-all-from-source \
				--print ''  -v \
				--print-provides \
				--prepare-build \
				--print '' \
		)
		return
	fi

	echo "check-changes: reading the provides with the awk parsers" >&2
	ListDistroProvides.fn.sh --all-provides > /dev/null
}

SyncCachedCheckChanges
