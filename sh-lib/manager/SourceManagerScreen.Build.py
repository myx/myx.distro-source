##
## SourceManagerScreen.Build.py -- `Build...` where the source console and the deploy console list their projects: the ingest,
## the index and the whole build, each started by --manager-build-start as a task on the line `build`.
## A part of the manager screen (LocalManagerScreen.py of myx.distro-.local, which executes it in its own namespace).
## It is plain text of the screen and is never run by itself.
##

CALLS["build-start"] = ["--manager-build-start"]
DIALOGS["build-start"] = {"title": "Build", "feeds": "buildstart", "first": "way",
                          "controls": ({"name": "about", "kind": "text"},
                                       {"name": "way", "kind": "radios", "label": "What to do"}),
                          "buttons": (("ok", "Start"), ("cancel", "Cancel"))}


def askBuildStart(state, row):
    openDialog(state, "build-start", {
        "about": {"lines": ["A deploy sends the source as it was last taken in and built. This runs as a task on the line `build`, one after another, and goes on when this console ends. It does not start while a deploy is under way."]},
        "way": {"options": [("ingest", "Take in what changed in the source"), ("index", "Make the index of the source anew"), ("distro", "Build everything: the folders distro and export are written anew")]},
    }, {"viewKey": viewKeyOf(state)})
    return ""


def submitBuildStart(state, dialog, button):
    askCall(state, "build-start", "", callWords("build-start") + [dialogValue(dialog, "way")], None, {"viewKey": dialog["about"]["viewKey"]})
    return None


ACTION_HANDLERS["build-start"] = askBuildStart
DIALOG_HANDLERS["build-start"] = submitBuildStart
ACTION_ANSWERS["build-start"] = lambda text, about, width: ("the build", [], "it is asked: Tasks and Lines, line build, task " + text.strip().partition("\t")[2])


## ---- the plugin: `Build...` ----

registerPlugin({
    "name": "build",
    "apps": ("source", "deploy"),
    "commands": (
        {"name": "buildstart", "keys": ("b",), "menu": ("view", 3), "label": "~B~uild...", "status": "Build", "window": "list", "views": ("projects",),
         "for": "the workspace", "does": ("action", "build-start"), "calls": ("build-start",)},
    ),
})
