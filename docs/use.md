# Use

[Back to the README](../README.md)

## Getting started

Open the console first. [Installation](installation.md) shows how.

Inside the console, call a tool by its full name (`.fn.sh` included), or through
the `Source` or `Distro` dispatcher:

	DistroSourcePrepare.fn.sh --ingest-distro-index-from-source
	Distro DistroSourcePrepare --ingest-distro-index-from-source

Run one command without an interactive session:

	echo "Distro DistroImageSync --all-tasks --execute-source-prepare-pull" \
		| ./DistroSourceConsole.sh --non-interactive

## Common tasks

Pull every configured source repository:

	Distro DistroImageSync --all-tasks --execute-source-prepare-pull

Pick up a local source edit. This is the narrow, everyday command: it syncs the
changed projects into the cache and republishes the index, naming each project it
touched:

	DistroSourcePrepare.fn.sh --ingest-distro-index-from-source

See what the build considers changed, before running anything:

	DistroSourcePrepare.fn.sh --scan-source-changes
	ListChangedSourceProjects.fn.sh

Build the whole pipeline, source through distro:

	BuildDistroFromSource.fn.sh

Rebuild only the final output-to-distro stage:

	BuildDistroFromSource.fn.sh --only

Keep going after a builder fails, instead of stopping at the first error:

	BuildDistroFromSource.fn.sh --continue

Regenerate the workspace `actions/` directory from per-project actions:

	RebuildActions.fn.sh

Clone or update one project from git:

	SyncGitSource.fn.sh <project-name> <git-repository-spec>

Start over from a clean tree:

	CleanAllOutputs.fn.sh

Ingesting source changes is not the same as building the distro. Use
`DistroSourcePrepare` to refresh the index after an edit, and
`BuildDistroFromSource` to produce deploy-ready output.

## Tasks and lines

`DistroSourceRunner.fn.sh` runs scripts as tasks. A task waits in a line until its turn, and it goes on after the console that asked for it is closed. Its output and its end are kept.

List the lines, then the tasks:

	DistroSourceRunner.fn.sh --line-list
	DistroSourceRunner.fn.sh --task-list

The Manager Console shows the same in `Workspace (System)` > `Tasks and Lines`, where a key stops a task. The Hub shows it under `Tasks and lines`.

## Ingest and build from a screen

In the Manager Console, `Build...` in the list of projects, key `b`, starts one of three:

- the ingest, which takes in what changed in the source.
- the index, made anew from the source.
- the whole build, which writes `distro/` and `export/` anew.

The Hub offers the same at the top of Deploys. Each runs as a task in the line `build`. The task fails where a step of the build failed, and its last lines name what is still wrong. A build and a deploy never run together when both are started this way. A build that somebody runs by hand is not noticed.

Planned: the sync of the sources as a task, which first names each project with work that is not committed.
