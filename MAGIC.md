# MAGIC.md — myx.distro-source

Team-owned notes for the magic-* team.

## Goal and where things live

- The package turns a workspace source tree into the index and the outputs that deploy installs. It owns stages 1–3 of the pipeline ([Formats](docs/formats.md)).
- `sh-scripts/` holds the stage runners, the per-project list tools and the clean tools.
- `builders/<stage>/` holds this package's own pipeline builders.
- `sh-lib/source-prepare/` and `sh-lib/source-process/` hold the stage logic. `sh-lib/source-context/` holds builder and action discovery.
- `sh-lib/SourceTools.Make*.include` generate the source console, the VS Code tasks and the `.code-workspace` file. `sh-lib/console-source-bashrc.rc` is the console.

## Ingesting source changes is not building the distro

- Building the distro repository prepares all output for deploy **without sources**.
- With live sources and a console open, ingest the source changes rather than building.
- `BuildDistroFromSource.fn.sh` is the build. `DistroSourcePrepare.fn.sh` is the ingest.
- The ingest's change-delta gate, and why its exit 0 proves nothing: [Troubleshooting](docs/troubleshooting.md). The cumulative list in `all-changed.index.txt` can still show a change while the recomputed delta is empty; the cumulative list is not the gate.

## `MDSC_SOURCE`/`MDSC_CACHED`/`MDSC_OUTPUT` are stage-scoped

Each stage script reassigns them. The per-stage values are in [Formats](docs/formats.md), "Stage variables".

## Builders

- Pipeline builders are carried by `myx.distro-source`, `myx.distro-deploy` and `myx.distro-agents`. One is `myx.distro-agents`'s own `builders/source-prepare/1201-agents-indices.sh`, which now makes every harness index at stage 1201. Its sibling `1202-harness-indices.sh` stays in place but builds nothing, saying in one line where the build is. The system, remote and `.local` packages carry none.
- Builder discovery is not limited to these packages: any project in the distro index may declare its own `builders/<stage>/<NNNN>-*.sh` and it is picked up.
- `source-publish` is a selectable build stage, discovered at `builders/source-publish/3???-*.sh`.
- `source-publish` shares the `3???` range with `image-prepare`. Discovery sorts by builder basename across stages, but a stage selection compiles to `grep '/builders/<stage>/'` and every runner selects exactly one stage. Each builder therefore runs in its own stage, in step-number order, and builders with the same step number run in parallel. The two stages mix only in the unfiltered listing. What basename keying does cost is discovery. `ScanSourceBuilders.include` keys its result map on the basename alone across every project and stage. Two builders sharing a basename therefore collapse to one, and the loser is never listed.

## `build.number`

- `builders/source-prepare/1201-increment.sh` maintains the counter. The file contract is in [Formats](docs/formats.md), "build.number".
- The pipeline's job ends at maintaining the number. What the project does with it is the project's own business — its code may read it, embed it, or ignore it entirely. The absence of a pipeline-side consumer is not a gap to close.

## The generated `.code-workspace` lists the workspace root

- `SourceTools.Make.BuildCodeWorkspaceData.include` lists the workspace root itself as a workspace folder, alongside the namespace roots, `output` and the two generated `.vscode` folders.
- It is listed because a VS Code chat client resolves its workspace-local locations, agent skills among them, against each listed folder. It never resolves them against the workspace directory. Without the root listed, everything installed at the workspace root is invisible to those clients, and no setting can name it. The settings that would are relative-only, so a value correct at one folder depth is wrong at every other. Details: `myx.distro-agents/MAGIC.md`, "VS Code skill discovery".
- The cost, double search hits: [Troubleshooting](docs/troubleshooting.md).

## `ListProjectSequence` takes a project name, and the bare script reads a different input mode

- The user-facing rules — project name, not provide-name; run it through the console; an unindexed project looks like one with no dependencies: [Troubleshooting](docs/troubleshooting.md).
- The trap is a name that is both a project name and a provide-name. It resolves, so the argument kind is never questioned. The next call against a name that is only a provide-name then reads as a defect in that project. It does not read as the wrong kind of argument.
- The bare `ListProjectSequence.fn.sh` resolves `--distro-from-cached` where the console resolves `--distro-from-source`, and it under-reports without saying so.
- An empty source-mode index, or a call answering exit 0 with an empty sequence, is a workspace state to check for. It is never a property of the tool.
- The `image-prepare:sync-source-files` source forms (`.`, `*`, `**`) and the two conditions for severing a project: [Formats](docs/formats.md) and [Troubleshooting](docs/troubleshooting.md).

## `Augments:` and `Suggests:` gate nothing

- `docs/formats.md` states it for both: `Augments:` is a soft dependency hint that does not gate builds, `Suggests:` is informational only.
- The shell parser, `sh-lib/source-prepare/ParseSourceProjectInfToCached.fn.include`, drops both silently and emits no file for either. The awk and Java parsers index `Augments` and nothing reads that index back.
- There is no non-forking specialisation mechanism behind either key. A project that needs to vary a base is forked or sequenced, never augmented.
- `Includes:` and `Builders:` are not keys of this schema at all. Neither appears in the `docs/formats.md` property list, and neither occurs in any `project.inf` in the tree. A pipeline builder is discovered by path, per "Builders" above, never declared by a key.

## `SourceConsole.include`'s prompt hook applies nothing

- The `--shell-prompt` arm reads `MDSC_INT_CD`, `cd`s to it and clears it, and cannot change the console's working directory. The `Source` wrapper sources this include inside `(…)`, and `PROMPT_COMMAND` calls that wrapper inside `$(…)`. Both statements therefore run two subshells below the interactive shell. The arm announces the change on stderr before applying nothing, which is why it reads as working.
- Full entry: `myx.distro-.local/MAGIC.md`, "The prompt hook announces a change it cannot apply" — read there, not duplicated here.

## `CleanAllOutputs.fn.sh` clears the deploy tier along with the build outputs

- What it removes: [Troubleshooting](docs/troubleshooting.md), "A clean removed more than expected".
- **`$MMDAPP/output` is deploy staging, not a rebuildable cache.** Deploy hard-errors without it — `myx.distro-deploy/sh-scripts/DeployProjectSsh.fn.sh:364` and `:495`, `InstallPrepareFiles.fn.sh:344` and `:352`. Clearing outputs therefore clears the deploy tier, which the name does not suggest.
- It takes no confirmation and no `--force`, and its tail runs on a bare invocation. Appropriate for a tool named for exactly what it clears, and recorded as behaviour rather than as a defect. This family states no confirmation convention for destructive operations anywhere.

## Palette tasks call a `.fn.sh` by name ()


- `sh-lib/workspace-commands.list` feeds every workspace palette. Each task calls its tool as `<Tool>.fn.sh`, by name, through the source console. Never as `Distro <Tool>`.
- "Ingest Source Changes" is `DistroSourcePrepare.fn.sh --ingest-distro-index-from-source`. "Pull/Sync All Known Sources" is `DistroImageSync.fn.sh --all-tasks --execute-source-prepare-pull`.
- A changed list reaches a workspace only after `DistroSourceTools.fn.sh --make-code-workspace` there.

## Source-stage commands that look generic ()


- `RebuildActions` and `RebuildKnownHosts` are the source stage of the pipeline. `myx.distro-deploy`'s `…FromDistro` commands run the same job on the built distro. Both stay where they are.
- `ListProjectDeclares`, `ListProjectKeywords`, `ListProjectProvides` and `ListProjectSequence` answer for one project what `myx.distro-system`'s `ListDistro*` commands answer for all. Their only tie to source is an existence check of `$MDSC_SOURCE/<project>/project.inf`. They stay in this package.

## A credential-class provides value is redacted

Content moved to "A credential-class provides value reaches the index whole", below. The heading above keeps the older wording and is no longer the rule.

## A credential-class provides value reaches the index whole

- `ParseSourceProjectInfToCached.fn.include` writes the per-project `project-provides.txt`, and every index copies it from there, so a value written there reaches all of them.
- A `Provides` row shaped `<directive>:context-variable:<name>:<operation>[:<arrayKey>]:<value>` is written as it stands, whatever the name holds. The value is what a build substitutes, so a value dropped there breaks the install that reads it.
- An empty value stays empty, because empty means unset to its reader.
- The credential words once matched here are PASSWORD, PASSWD, HTPASSWD, PASSPHRASE, SECRET, TOKEN, APIKEY, API_KEY, PRIVATE_KEY, ACCESS_KEY and CREDENTIAL, with an optional plural `S`. None of them changes how a row is written.
- The `myx.distro-system` index writer repeats no rule of its own, so what this writer emits is what the index carries.

## The runner of tasks

- `DistroSourceRunner.fn.sh` runs scripts as tasks in lines. Its program is `sh-lib/runner/SourceRunner.py`, and its help states the operations.
- It is no service. Each task has a keeper, a process of its own in a session of its own, that runs the script, writes how it ended and settles its line.
- It is Python for its lock. A `flock` ends with its holder, whatever killed it. A shell has no such lock on all three platforms.
- The state of a task is read from what is there, and never kept. An end that is written decides. Then the lock of the keeper, then the process of the script by its number and its session.
- Only the holder of the lock of a line starts a keeper, and only for a task that nobody holds. Without that rule a line and a keeper can wait for each other for good.
- The process that becomes the script writes `started.json` itself, before it becomes it. A kill before that leaves the task waiting, and it is started again. A kill after it never runs the script twice.
- A stop is a file, `stop.json`, that the keeper looks for. Nobody signals the number of a keeper that is only on record. A stop whose keeper is gone reads as running, and a settling starts another keeper for it.
- A number on record counts only in the same run of the host or its container, which `started.json` names. The clock is no proof of that: it can be set.
- A failed list of processes is never an empty one: the stop tries again, and a reader says running.
- `--task-put` runs any script its caller names. Whoever serves people calls it only for declared actions.
- The consoles show its lines and tasks and stop one through `--manager-task-*`, which `LocalTools.ManagerTask.include` of `myx.distro-.local` answers by calling the program. The folder on the screen is `sh-lib/manager/SourceManagerScreen.Tasks.py`, a part that this package lists in `sh-lib/config/screen-parts.list`.
- The line `build` holds what `--manager-build-start` starts: the ingest, the index or the whole build. The line `deploy` holds the deploys. The start of either is refused while the other line has a task, because a deploy sends what the build writes. The runner itself knows nothing of that: the rule stands in the two includes of `myx.distro-.local` that start them.
- The build commands go on after a builder that failed and end with 0. So a task of the line `build` runs them through `LocalManagerBuildRun.sh` of `myx.distro-.local`, which asks `DistroBuildProblems` afterwards and fails where a problem stands.
- `sh-test/SourceRunnerCheck.test.sh` is its check.

## MDCI change hooks: the direction

Audience: whoever designs MDCI's change hooks.

**Wanted**

- MDCI gets its own change hook, designed afresh.
- Any change in source counts, however it arrives. Nothing depends on there being a commit.
- A web hook is one way changes arrive and one trigger. It pulls (hopefully without conflict), then starts the build ingest.
- Ingest looks for what has to be done and records the changes, whether it runs in full or on the changes only.
- The chain is: source changed, then ingested, then the `Build*.fn.sh` tools run for what is affected. A binary or any other output is rebuilt only when its relevant source actually changed.
- The recorded changes are then processed through a queue, with stats on it. Whether projects run in a sequence is open.
- A hook runs for each changed project whose declared globs match the changed files.

**Already there, to build on**

- Change detection here: `DistroSourcePrepare.fn.sh --scan-source-changes` and `--ingest-distro-index-from-source`, `ListChangedSourceProjects.fn.sh`, and the changed-project index files the ingest writes.
- Hook declarations in `project.inf`: an `mdci-common-hook:` line names a selector, a watched path, and the package and script to run.
- Executor choice: an `…-executor-host:<host>:` line says which host runs a project's hooks.
- A hook runner that works this way exists elsewhere: it takes a forge webhook, pulls the changed projects and what they require, ingests, matches the changed paths against the declared hooks, and runs the scripts.

**Not done**

- No `myx.distro-*` tool runs a hook. `ListDistroDeclares.fn.sh` only lists the declarations.

## Project settings are read in one place


- `sh-lib/DistroSource.ProjectContextVariables.include` is the one reader of `context-variable:` lines, for the `image-prepare` and the `image-install` stage. `myx.distro-deploy` calls it too: deploy requires source, so the reader lives here.
- A builder reads one setting of a project with `DistroSourceProjectSetting <project> <setting>` of `sh-lib/lib.distro-source.include`. The nearest project wins, and a setting that nobody sets is named on stderr with status 1.
- The reader prints `export NAME=value` with the value quoted by `%q`. A consumer evaluates the line and never strips its quotes.
- A value in `project.inf` holds no spaces. A value with spaces, quotes or line breaks comes from a file, with the `import` operation.
- `sh-lib/DistroSource.CheckSourcePath.include` resolves the source paths that the prepare and install directives name, for both packages.
