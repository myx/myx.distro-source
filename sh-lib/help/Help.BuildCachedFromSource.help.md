📘 syntax: BuildCachedFromSource.fn.sh [--continue]
📘 syntax: BuildCachedFromSource.fn.sh [--help|--help-syntax]

##  Summary:

		Build stage 1: ingests source projects and runs source-prepare builders to produce
		.local/source-cache/prepare for downstream stages.

##  Arguments:

		None. This command accepts no positional arguments.

##  Options:

		--continue
			Accepted and changes nothing: a failed builder is listed
			under Problems and the remaining builders always run.

		--help
			Prints command help and exits before running stage 1.

		--help-syntax
			Prints syntax summary and exits.

##  Examples:

		# Run source->prepared stage
		`BuildCachedFromSource.fn.sh`
