"""SourceRunner.py -- the program of DistroSourceRunner.fn.sh: lines of tasks, in files under .local/source-runner of the workspace.

There is no service. Each task has a keeper, a process of its own that runs the script, writes how it ended and settles its line.
The keeper holds the kernel lock on the file `hold` of its task for its whole life, so the lock tells whether it lives, whatever killed it.
Without a keeper the process of the script tells whether the task is at work, by its number and its session.
Exit 10 is a refusal, its reason on stderr. The operations are in the help of the command."""

import codecs
import datetime
import fcntl
import json
import os
import re
import secrets
import shutil
import subprocess
import sys

STORE_ROOT = os.path.join(os.environ["MMDAPP"], ".local", "source-runner")
LINE_WAYS = ("parallel", "one-at-time", "queue", "queue-latest")
FACT_NAMES = ("name", "action", "project", "revision", "trigger", "change", "matched", "by", "group", "account")
## Every script gets these and no more: a task of a queue is started by the one before it, and a caller may hold secrets.
KEPT_SETTINGS = ("PATH", "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "MMDAPP", "MDLT_ORIGIN")
PIECE_BYTES = 65536


class RunnerRefusal(Exception):
    pass


def line_folder(lineName):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", lineName):
        raise RunnerRefusal("not a name of a line: %s" % lineName)
    return os.path.join(STORE_ROOT, "lines", lineName)


def task_folder(taskName):
    taskPath = os.path.join(STORE_ROOT, "tasks", taskName)
    if not re.fullmatch(r"action-[0-9TZ]+-[0-9a-f]+", taskName) or not os.path.isdir(taskPath):
        raise RunnerRefusal("no such task: %s" % taskName)
    return taskPath


def moment_now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def read_record(recordPath):
    try:
        with open(recordPath, encoding="utf-8") as recordFile:
            return json.load(recordFile)
    except FileNotFoundError:
        return None
    except ValueError:
        ## A torn file is a file with nothing in it: it was written, and it stops nobody.
        return {}


def write_record(recordPath, recordData, isOnce=False):
    """Whole or not at all. With isOnce the first writer wins, and a later one changes nothing."""
    writtenPath = "%s.%s" % (recordPath, secrets.token_hex(4))
    with open(writtenPath, "x", encoding="utf-8") as writtenFile:
        json.dump(recordData, writtenFile, ensure_ascii=False)
        writtenFile.flush()
        os.fsync(writtenFile.fileno())
    if not isOnce:
        return os.replace(writtenPath, recordPath)
    try:
        os.link(writtenPath, recordPath)
    except FileExistsError:
        pass
    os.unlink(writtenPath)


def write_end(taskPath, endState, **endFacts):
    write_record(taskPath + "/end.json", dict(endFacts, state=endState, ended=moment_now()), isOnce=True)


def is_held(taskPath):
    with open(taskPath + "/hold") as holdFile:
        try:
            ## Shared, so two readers never take each other for a keeper.
            fcntl.flock(holdFile, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
    return False


def is_script_alive(startData):
    try:
        return os.getsid(startData.get("process", 0) or -1) == startData["session"]
    except (OSError, OverflowError):
        return False


def read_state(taskPath):
    """What the files of a task say now: its state, and the facts of its start and its end."""
    ## The lock is asked before the files are read: whatever a keeper wrote before it went is then seen.
    isHeld = is_held(taskPath)
    startData = read_record(taskPath + "/started.json")
    endData = read_record(taskPath + "/end.json")
    startFacts = {"started": startData["started"]} if startData else {}
    if endData is not None:
        return {**startFacts, "state": "unknown", "reason": "how it ended cannot be read", **endData} if not endData else {**startFacts, **endData}
    if isHeld or startData and is_script_alive(startData):
        return dict(startFacts, state="running")
    if startData is None:
        return {"state": "waiting"}
    return dict(startFacts, state="unknown", reason="its processes are gone, and none wrote how it ended")


def read_task(taskPath):
    taskData = read_record(taskPath + "/task.json")
    return {"id": os.path.basename(taskPath), **{factName: factValue for factName, factValue in taskData.items() if factName not in ("words", "settings")}, **read_state(taskPath)}


class LineChange:
    """The lock of a line, for as long as the line is read and changed."""

    def __init__(self, lineName):
        self.linePath = line_folder(lineName)
        if not read_record(self.linePath + "/line.json"):
            raise RunnerRefusal("no such line: %s" % lineName)

    def __enter__(self):
        self.lockFile = open(self.linePath + "/lock", "w")
        fcntl.flock(self.lockFile, fcntl.LOCK_EX)
        self.lineData = read_record(self.linePath + "/line.json")
        return self

    def __exit__(self, *errorFacts):
        self.lockFile.close()

    def read_entries(self):
        """The tasks that have not ended, in order, as pairs of path and state. Entries of the others go."""
        openTasks = []
        for entryName in sorted(os.listdir(self.linePath + "/entries")):
            taskPath = os.path.join(STORE_ROOT, "tasks", entryName.partition(".")[2])
            ## An entry is written before its task, so a put that was killed between the two leaves one without a task.
            taskState = read_state(taskPath) if os.path.isdir(taskPath) else {"state": "stopped"}
            if taskState["state"] == "unknown":
                write_end(taskPath, "unknown", reason=taskState["reason"])
            if taskState["state"] in ("waiting", "running"):
                openTasks.append((taskPath, taskState["state"]))
            else:
                os.unlink(os.path.join(self.linePath, "entries", entryName))
        return openTasks

    def settle_line(self):
        openTasks = self.read_entries()
        if self.lineData["way"] == "queue-latest":
            waitingPaths = [taskPath for taskPath, taskState in openTasks if taskState == "waiting"]
            for olderPath in waitingPaths[:-1]:
                write_end(olderPath, "stopped", reason="replaced by %s" % os.path.basename(waitingPaths[-1]))
            openTasks = self.read_entries()
        for taskPath, taskState in openTasks:
            if taskState == "waiting":
                start_keeper(self.lineData["name"], taskPath)
            if self.lineData["way"] != "parallel" and read_state(taskPath)["state"] in ("waiting", "running"):
                return


def start_keeper(lineName, taskPath):
    """Starts the keeper of a task with the lock of the task handed over. A keeper killed before the script began leaves the task waiting."""
    with open(taskPath + "/hold", "w") as holdFile:
        fcntl.flock(holdFile, fcntl.LOCK_EX)
        try:
            subprocess.Popen([sys.executable, "-B", os.path.abspath(__file__), "--keep", lineName, taskPath], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, pass_fds=[holdFile.fileno()], start_new_session=True)
        except OSError as startError:
            write_end(taskPath, "failed", reason="could not start: %s" % startError)


def keep_task(lineName, taskPath):
    ## The process that becomes the script writes its own number, so a script never runs unknown to the store.
    def write_start():
        write_record(taskPath + "/started.json", {"started": moment_now(), "process": os.getpid(), "session": os.getsid(0)}, isOnce=True)

    try:
        taskData = read_record(taskPath + "/task.json")
        with open(taskPath + "/input", "rb") as inputFile, open(taskPath + "/output", "ab") as outputFile:
            exitStatus = subprocess.Popen(taskData["words"], stdin=inputFile, stdout=outputFile, stderr=subprocess.STDOUT, cwd=os.environ["MMDAPP"], env=dict(taskData["settings"], MDCI_TASK=taskData["id"]), preexec_fn=write_start).wait()
        write_end(taskPath, "failed" if exitStatus else "done", status=exitStatus if exitStatus >= 0 else 128 - exitStatus)
    except Exception as startError:
        write_end(taskPath, "failed", reason="could not start: %s: %s" % (type(startError).__name__, startError))
    with LineChange(lineName) as lineChange:
        lineChange.settle_line()


def set_line(lineName, wayName, limitText=None):
    if limitText is None:
        limitText = "100" if wayName == "queue" else "0"
    if wayName not in LINE_WAYS or not re.fullmatch("[0-9]{1,6}", limitText):
        raise RunnerRefusal("a line takes a way, one of %s, and a limit of 0 or more" % ", ".join(LINE_WAYS))
    if int(limitText) and wayName not in ("parallel", "queue"):
        raise RunnerRefusal("the way %s takes no limit" % wayName)
    linePath = line_folder(lineName)
    os.makedirs(linePath + "/entries", exist_ok=True)
    write_record(linePath + "/line.json", {"name": lineName, "way": wayName, "limit": int(limitText)})


def line_names():
    return [lineName for lineName in sorted(os.listdir(os.path.join(STORE_ROOT, "lines"))) if read_record(os.path.join(STORE_ROOT, "lines", lineName, "line.json"))]


def list_lines():
    lineRows = []
    for lineName in line_names():
        with LineChange(lineName) as lineChange:
            openTasks = lineChange.read_entries()
            lineRows.append(dict(lineChange.lineData, **{stateName: [os.path.basename(taskPath) for taskPath, taskState in openTasks if taskState == stateName] for stateName in ("running", "waiting")}))
    print(json.dumps(lineRows, ensure_ascii=False))


def put_task(lineName, *putWords):
    taskFacts = {}
    while putWords[:1] == ("--fact",):
        factName, equalSign, factValue = "".join(putWords[1:2]).partition("=")
        if factName not in FACT_NAMES or not equalSign:
            raise RunnerRefusal("a fact is <name>=<value>, with one of the names %s" % ", ".join(FACT_NAMES))
        if factName == "project":
            taskFacts.setdefault("projects", []).append(factValue)
        else:
            taskFacts[factName] = factValue
        putWords = putWords[2:]
    if putWords[:1] != ("--",) or not putWords[1:2] or not putWords[1]:
        raise RunnerRefusal("the script is expected after --")
    taskName = "action-%s-%s" % (datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ"), secrets.token_hex(4))
    taskPath = os.path.join(STORE_ROOT, "tasks", taskName)
    lineChange = LineChange(lineName)
    newPath = os.path.join(STORE_ROOT, "new", taskName)
    os.makedirs(newPath)
    try:
        ## The input may come slowly, so it is taken before the lock of the line.
        with open(newPath + "/input", "wb") as inputFile:
            shutil.copyfileobj(sys.stdin.buffer, inputFile)
        for emptyName in ("output", "hold"):
            open(os.path.join(newPath, emptyName), "x").close()
        with lineChange:
            lineChange.settle_line()
            openTasks = lineChange.read_entries()
            lineLimit = lineChange.lineData["limit"]
            if lineChange.lineData["way"] == "one-at-time" and openTasks:
                raise RunnerRefusal("the line %s is at work on %s" % (lineName, os.path.basename(openTasks[0][0])))
            if lineLimit and len(openTasks) >= lineLimit:
                raise RunnerRefusal("the line %s is full: it holds %d" % (lineName, lineLimit))
            write_record(newPath + "/task.json", dict(taskFacts, id=taskName, kind="action", line=lineName, asked=moment_now(), words=putWords[1:], settings={settingName: os.environ[settingName] for settingName in KEPT_SETTINGS if settingName in os.environ}))
            entryNumber = max([int(entryName.partition(".")[0]) for entryName in os.listdir(lineChange.linePath + "/entries")], default=0) + 1
            open(os.path.join(lineChange.linePath, "entries", "%08d.%s" % (entryNumber, taskName)), "x").close()
            os.rename(newPath, taskPath)
            lineChange.settle_line()
    finally:
        shutil.rmtree(newPath, ignore_errors=True)
    print(taskName)


def list_tasks():
    tasksRoot = os.path.join(STORE_ROOT, "tasks")
    print(json.dumps([read_task(os.path.join(tasksRoot, taskName)) for taskName in sorted(os.listdir(tasksRoot))], ensure_ascii=False))


def show_task(taskName):
    print(json.dumps(read_task(task_folder(taskName)), ensure_ascii=False))


def show_output(taskName, positionText):
    taskPath = task_folder(taskName)
    if not re.fullmatch("[0-9]{1,18}", positionText):
        raise RunnerRefusal("a position is a number of bytes: %s" % positionText)
    ## The state is read first: what is written after it is found by the next call.
    isAtWork = read_state(taskPath)["state"] in ("waiting", "running")
    with open(taskPath + "/output", "rb") as outputFile:
        outputFile.seek(int(positionText))
        pieceBytes = outputFile.read(PIECE_BYTES)
        isMore = isAtWork or bool(outputFile.read(1))
    ## A character cut in two by the end of the piece is left for the next one.
    pieceDecoder = codecs.getincrementaldecoder("utf-8")("replace")
    pieceText = pieceDecoder.decode(pieceBytes, final=not isMore)
    print(json.dumps({"text": pieceText, "next": int(positionText) + len(pieceBytes) - len(pieceDecoder.getstate()[0]), "isMore": isMore}, ensure_ascii=False))


def settle_lines():
    for lineName in line_names():
        with LineChange(lineName) as lineChange:
            lineChange.settle_line()


RUNNER_OPERATIONS = {
    "--line-set": (set_line, 2, 3), "--line-list": (list_lines, 0, 0), "--lines-settle": (settle_lines, 0, 0),
    "--task-put": (put_task, 2, None), "--task-list": (list_tasks, 0, 0), "--task-read": (show_task, 1, 1), "--task-output": (show_output, 2, 2),
    "--keep": (keep_task, 2, 2),
}


def run_operation(operationName="", *operationWords):
    operationFunction, leastWords, mostWords = RUNNER_OPERATIONS.get(operationName, (None, 0, 0))
    if operationFunction is None:
        raise RunnerRefusal("no such operation: %s" % operationName)
    if len(operationWords) < leastWords or mostWords is not None and len(operationWords) > mostWords:
        raise RunnerRefusal("%s: a wrong number of words, see --help" % operationName)
    os.makedirs(STORE_ROOT, mode=0o700, exist_ok=True)
    for folderName in ("lines", "tasks", "new"):
        os.makedirs(os.path.join(STORE_ROOT, folderName), exist_ok=True)
    operationFunction(*operationWords)


try:
    run_operation(*sys.argv[1:])
except RunnerRefusal as refusalError:
    print("⛔ ERROR: DistroSourceRunner: %s" % refusalError, file=sys.stderr)
    sys.exit(10)
