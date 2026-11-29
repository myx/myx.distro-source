# Extension

[Back to the README](../README.md)

Add to the source build by putting a file where the tooling already looks. Four places are open: a builder, an action, a workspace command and a tool. [Formats](formats.md) carries the file formats, and [Commands](commands.md) the command reference.

## Add a builder

A builder runs one step of a build stage. Put it at `builders/<stage>/<NNNN>-<name>.sh` in any project the index holds.

- A stage is a folder. This package carries `source-prepare`, `source-process` and `image-prepare`. `source-publish` is selectable.
- `NNNN` orders the step inside its stage, and builders sharing a step number run in parallel.
- No `project.inf` key declares a builder. Discovery finds it by its path alone.
- A builder's file name must be unique across every project and every stage. When two share a name, the listing keeps one and the other never runs.
- A stage selection runs exactly one stage, so each builder runs in its own stage.

This package's own builders under `builders/` are the worked examples. [Formats](formats.md), "Builder files", states the discovery rules in full.

## Add an action

An action is a shell script under `actions/distro/<group>/<name>.sh` in any project. It checks for the folder it needs, then calls a tool by its path.

`RebuildActions.fn.sh` collects each project's `actions/` folder and generates the action script set from it, so a new action file needs no other registration.

## Add a workspace command

Add one line to `sh-lib/workspace-commands.list`. Its fields are the name with its emoji, how it runs, then the command, a tab between each.

- `output` runs unattended and follows what it writes. `terminal` gives it the whole terminal.
- `$MMDAPP` inside a command is the root of the workspace it runs in.
- Two products read the list: the editor's palette tasks, and the console's place commands.
- A changed list reaches a workspace only after `DistroSourceTools.fn.sh --make-code-workspace` runs there.

## Add a tool

A tool is `sh-scripts/<Name>.fn.sh`. It defines the shell function `<Name>`, and it ends in a `case` arm that calls that function when the file runs directly. That arm is what lets one file serve both as a sourced library and as a command.

Give the tool a help pair under `sh-lib/help/`: `Help.<Name>.help.md` for the manual, and `Help.<Name>.include` for the short forms. Copy the form of an existing pair.
