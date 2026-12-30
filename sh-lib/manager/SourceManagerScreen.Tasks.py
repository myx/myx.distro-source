##
## SourceManagerScreen.Tasks.py -- the folder `Tasks and Lines` of `Workspace (System)`: the lines of tasks of this workspace, the tasks of each, one with the end of its output, and its stop.
## Its reads and its act are `--manager-task-*`, which the runner of tasks of this package answers.
## A part of the manager screen (LocalManagerScreen.py of myx.distro-.local, which executes it in its own namespace).
## It is plain text of the screen and is never run by itself.
##

import json

## How the tasks of a line run together, in the words of the rig portal.
TASK_WAYS = {"parallel": "all at once", "one-at-time": "one, no line", "queue": "one after another", "queue-latest": "only the newest waits"}
FOLDER_WORDS["tasks"] = "what runs in this workspace and what waits, by its line"

CALLS["task-stop"] = ["--manager-task-stop", "{id}"]
DIALOGS["task-stop"] = {"title": "Stop the task", "feeds": "taskstop", "controls": ({"name": "about", "kind": "text"},), "buttons": (("ok", "Stop"), ("cancel", "Cancel"))}


def taskIsOpen(taskHeld):
    return taskHeld["state"] in ("running", "waiting")


## A moment of the runner, for the eye, in the time of this host.
def taskMoment(momentText):
    return datetime.datetime.strptime(momentText + "+0000", "%Y-%m-%dT%H:%M:%S.%fZ%z").astimezone().strftime("%Y-%m-%d %H:%M:%S") if momentText else ""


## What `--manager-task-list` printed: the lines for the folder, and for each its tasks: what runs, what waits in its order, then what has ended, the newest first.
def taskLevels(folderLevel, listText):
    listRead = json.loads(listText)
    tasksByLine = dict((lineHeld["name"], []) for lineHeld in listRead["lines"])
    for taskHeld in reversed(listRead["tasks"]):
        tasksByLine.setdefault(taskHeld["line"], []).append(taskHeld)
    linesByName = dict((lineHeld["name"], lineHeld) for lineHeld in listRead["lines"])
    rowsByLevel = {folderLevel: []}
    for lineName, lineTasks in sorted(tasksByLine.items()):
        lineHeld = linesByName.get(lineName, {"name": lineName, "way": "", "limit": 0, "running": [], "waiting": []})
        openOrder = dict((taskName, openPlace) for openPlace, taskName in enumerate(lineHeld["running"] + lineHeld["waiting"]))
        lineRow = newRow(lineName, lineName, "task-line", True, [lineName, lineHeld["way"]])
        lineRow["taskLine"] = dict(lineHeld, hasOlder=bool(listRead["next"]))
        lineRow["tail"] = ", ".join("%d %s" % (len(lineHeld[openState]), openState) for openState in ("running", "waiting") if lineHeld[openState])
        rowsByLevel[folderLevel].append(lineRow)
        rowsByLevel["%s/%s" % (folderLevel, lineName)] = taskRows = []
        for taskHeld in sorted(lineTasks, key=lambda taskHeld: openOrder.get(taskHeld["id"], len(openOrder))):
            taskRow = newRow(taskHeld["id"], taskHeld.get("name") or taskHeld.get("action") or taskHeld["id"], "task", False, [str(factValue) for factValue in taskHeld.values()])
            taskRow["task"] = taskHeld
            taskRow["tail"] = taskHeld["state"]
            taskRows.append(taskRow)
    return rowsByLevel


ROW_FORMS["task-lines"] = {"parse": lambda readKey, level, text: taskLevels(level, text)}
ROW_FORMS["line-tasks"] = {"parse": lambda readKey, level, text: taskLevels(level.rpartition("/")[0], text)}
VIEW_FORMS["task-read"] = dict(formRow("task-read", json.loads, "always"), fills="info")


## The table of the folder, or how a line is made where there is none.
def taskLinesSummary(state, path, row, form):
    lineRows = listedRows(state, path)
    if lineRows is None:
        return None
    if not lineRows:
        return [looked("No line of tasks is set up here.", BOLD), "", "One is made by DistroSourceRunner.fn.sh --line-set <line> <way>, and a task is put into it by --task-put."]
    return tableSummaryLines(state, ("LINE", "ITS TASKS RUN", "LIMIT", "RUNS", "WAIT"), [[lineRow["id"], TASK_WAYS.get(lineRow["taskLine"]["way"], ""), str(lineRow["taskLine"]["limit"] or "-"), str(len(lineRow["taskLine"]["running"])), str(len(lineRow["taskLine"]["waiting"]))]
                                     for lineRow in lineRows], ("key", "text", "text", "text", "text"))


## The table of a line. That older tasks are not listed is said, since only the newest are read.
def lineTasksSummary(state, path, row, form):
    taskRows = listedRows(state, path)
    if taskRows is None:
        return None
    hasOlder = any(lineRow["taskLine"]["hasOlder"] for lineRow in listedRows(state, path[:-1]) or ())
    return (tableSummaryLines(state, ("TASK", "STATE", "ASKED", "BY"), [[taskRow["label"], taskRow["task"]["state"], taskMoment(taskRow["task"]["asked"]), taskRow["task"].get("by") or taskRow["task"].get("account") or "-"] for taskRow in taskRows],
                              ("key", "enum", "text", "text")) if taskRows else [looked("The line is empty.", BOLD)]) + (["", "Older tasks are not listed here: DistroSourceRunner.fn.sh --task-list prints them all."] if hasOlder else [])


## The left window of a task: its facts, the end of its output and how it ended. It stays at the last line, as a log does.
def taskFocus(state, row):
    if not row.get("task"):
        return None
    taskRead = state.view["info"]
    taskHeld = taskRead["task"] if taskRead else row["task"]
    if not state.view["feeds"]:
        state.view["feeds"] = state.view["follow"] = True
    paneWidth = max(10, state.viewWidth - 1)
    focusLines = [looked(row["label"], BOLD)] + factLines([(factName, factValue, factLook) for factName, factValue, factLook in (
        ("state", taskHeld["state"], stateLook(taskHeld["state"])), ("reason", taskHeld.get("reason", ""), None), ("exit status", str(taskHeld.get("status", "")), None),
        ("line", taskHeld["line"], None), ("action", taskHeld.get("action", ""), None), ("projects", ", ".join(taskHeld.get("projects", ())), None), ("revision", taskHeld.get("revision", ""), None),
        ("change", taskHeld.get("change", ""), None), ("trigger", taskHeld.get("trigger", ""), None), ("matched", taskHeld.get("matched", ""), None), ("by", taskHeld.get("by", ""), None),
        ("account", taskHeld.get("account", ""), None), ("group", taskHeld.get("group", ""), None), ("asked", taskMoment(taskHeld["asked"]), None),
        ("started", taskMoment(taskHeld.get("started")), None), ("ended", taskMoment(taskHeld.get("ended")), None), ("id", taskHeld["id"], None)) if factValue], state.viewWidth)
    if not taskRead:
        readFailed = state.failed.get("view:" + viewKeyOf(state))
        return focusLines + (["", "Its output could not be read: " + readFailed] if readFailed else [])
    focusLines += headingLines("Output")
    if taskRead["output"]["position"]:
        focusLines += wrapToCells("Older output is not shown here. DistroSourceRunner.fn.sh --task-output %s 0 prints it from the start." % taskHeld["id"], paneWidth) + [""]
    outputText = taskRead["output"]["text"]
    ## the end of a long output begins inside a line, which is left out
    if taskRead["output"]["position"] and "\n" in outputText:
        outputText = outputText.partition("\n")[2]
    focusLines += [cellLine for textLine in outputText.rstrip("\n").split("\n") for cellLine in (wrapToCells(outputLine(textLine), paneWidth) or [""])] if outputText else ["Nothing is written yet." if taskIsOpen(taskHeld) else "It wrote nothing."]
    return focusLines if taskIsOpen(taskHeld) else focusLines + ["", looked(taskHeld["state"] + ("" if taskHeld.get("status") is None else ", exit status %s" % taskHeld["status"]), stateLook(taskHeld["state"]))]


## ---- the stop ----

def taskStopRefusal(state, row):
    if row is None or not row.get("task"):
        return "that is no task"
    return "" if taskIsOpen(row["task"]) else "it has ended: it is " + row["task"]["state"]


def askTaskStop(state, row):
    openDialog(state, "task-stop", {"about": {"lines": [("task", row["label"]), ("line", row["task"]["line"]), "It never starts." if row["task"]["state"] == "waiting"
               else "Its script and everything it started are asked to end, and killed after 10 seconds. Then the next task of the line starts."]}}, {"id": row["id"], "viewKey": viewKeyOf(state)})
    return ""


def submitTaskStop(state, dialog, button):
    askCall(state, "task-stop", dialog["about"]["id"], callWords("task-stop", dialog["about"]["id"]), None, {"viewKey": dialog["about"]["viewKey"]})
    return None


ACTION_HANDLERS["task-stop"] = askTaskStop
ACTION_FITS["task-stop"] = lambda state, row: not taskStopRefusal(state, row)
ACTION_REFUSALS["task-stop"] = taskStopRefusal
DIALOG_HANDLERS["task-stop"] = submitTaskStop
ACTION_ANSWERS["task-stop"] = lambda text, about, width: ("the stop", [], "the task is stopped")


## ---- the plugin: `Tasks and Lines` ----

registerPlugin({
    "name": "tasks",
    "apps": ("agents", "local", "source", "deploy", "remote"),
    "rows": {"@workspace": (("tasks", "Tasks and Lines", "tasks-folder", True),)},
    "summaries": {"@workspace/tasks": {"lines": "taskLinesSummary"}, "@workspace/tasks/*": {"lines": "lineTasksSummary"}},
    "focus": {"@workspace/tasks/*": "taskFocus"},
    "reads": {
        "list:@workspace/tasks": {"operation": ["--manager-task-list"], "rows": "task-lines"},
        "list:@workspace/tasks/*": {"operation": ["--manager-task-list"], "rows": "line-tasks"},
        ## asked again on the period while it is shown, so the output of a task at work goes on
        "view:@workspace/tasks/*:task": {"operation": ["--manager-task-read", "{id}"], "rows": "task-read", "needs": "task"},
    },
    "commands": (
        {"name": "taskstop", "keys": ("x",), "menu": ("view", 3), "label": "Stop the tas~k~...", "status": "Stop", "window": "list", "views": ("@workspace/tasks/*",),
         "for": "a task that has not ended", "on": ("@workspace/tasks/*:task",), "says": "stop", "does": ("action", "task-stop"), "calls": ("task-stop",)},
    ),
})
