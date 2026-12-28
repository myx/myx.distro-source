## Builds the dependency index of the output tier: the order every project is built and installed in.
## Java builds it only where the Java path is chosen and javac is there, as in the stage runners. Otherwise the awk parsers do.

PrepareBuildDependencyIndex(){
	if [ javac = "${MDSC_JAVAC:-}" ] && command -v javac >/dev/null 2>&1 ; then
		Require DistroSourceCommand
		## in a subshell: the Java launcher switches the shell to stop on the first failure
		(
			DistroSourceCommand \
				-v${MDSC_DETAIL:+v} \
				--import-from-source --select-all-from-source \
				--print ''  -v \
				--build-all \
				--print '' \
		)
		return
	fi

	echo "dependency-index: building with the awk parsers" >&2
	ListDistroSequence.fn.sh --all > /dev/null
}

PrepareBuildDependencyIndex
