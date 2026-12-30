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
import signal
import subprocess
import sys
import time

LINE_WAYS = ("parallel", "one-at-time", "queue", "queue-latest")
FACT_NAMES = ("name", "action", "project", "revision", "trigger", "change", "matched", "by", "group", "account")
## Every script gets these and no more: a task of a queue is started by the one before it, and a caller may hold secrets.
KEPT_SETTINGS = ("PATH", "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "MMDAPP", "MDLT_ORIGIN")
PIECE_BYTES = 65536
STOP_SECONDS = 10
## The runner's own calls of base tools never depend on the PATH of who put the task.
TOOL_SETTINGS = {"PATH": "/bin:/usr/bin:/sbin:/usr/sbin", "LC_ALL": "C"}


class RunnerRefusal(Exception):
    pass


def line_folder(lineName):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", lineName):
        raise RunnerRefusal("not a name of a line: %s" % lineName)
    return "lines/" + lineName


def task_folder(taskName):
    if not re.fullmatch(r"action-[0-9TZ]+-[0-9a-f]+", taskName) or not os.path.isdir("tasks/" + taskName):
        raise RunnerRefusal("no such task: %s" % taskName)
    return "tasks/" + taskName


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


def read_host():
    """What names this run of the host, or of its container: process numbers mean nothing in another one."""
    try:
        with open("/proc/sys/kernel/random/boot_id") as bootFile, open("/proc/1/stat") as firstFile:
            ## A container that began again has the boot of its host, and another start of process 1: field 22, counted behind the name in brackets.
            return "%s %s" % (bootFile.read().strip(), firstFile.read().rpartition(")")[2].split()[19])
    except FileNotFoundError:
        ## Darwin has the first, FreeBSD the second.
        return subprocess.run(["sysctl", "-in", "kern.bootsessionuuid", "kern.boot_id"], stdin=subprocess.DEVNULL, capture_output=True, text=True, env=TOOL_SETTINGS, check=True).stdout.strip()


def read_processes(startData):
    """The processes that are now, without this one and without the dead: their sessions, the children of each, and whether the numbers of a start are still its own."""
    processSessions, childNumbers, firstAge = {}, {}, None
    taskAge = (datetime.datetime.now(datetime.timezone.utc) - datetime.datetime.strptime(startData["started"] + "+0000", "%Y-%m-%dT%H:%M:%S.%fZ%z")).total_seconds()
    ## Split at the newline alone: the words of any process may hold what else ends a line for Python.
    for processLine in subprocess.run(["ps", "-axww", "-o", "pid=", "-o", "ppid=", "-o", "stat=", "-o", "etime=", "-o", "args="], stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8", errors="replace", env=TOOL_SETTINGS, check=True).stdout.split("\n")[:-1]:
        numberText, parentText, processState, ageText, processWords = (processLine.split(None, 4) + [""])[:5]
        processNumber = int(numberText)
        if processState.startswith("Z") or processNumber == os.getpid():
            continue
        if processNumber == startData["session"] and re.fullmatch("([0-9]+-)?[0-9:]+", ageText):
            dayText, dashSign, clockText = ageText.rpartition("-")
            firstAge = int(dayText or 0) * 86400 + sum(int(clockPart) * 60 ** clockPlace for clockPlace, clockPart in enumerate(reversed(clockText.split(":"))))
        try:
            processSessions[processNumber] = os.getsid(processNumber)
        except OSError:
            continue
        ## A keeper is the child of whoever settled the line, and belongs to a task of its own.
        if " --keep " not in processWords or os.path.basename(__file__) not in processWords:
            childNumbers.setdefault(int(parentText), []).append(processNumber)
    ## A keeper knows its own session. Else the first process of the session is gone, or on its way out: a younger one means that the number came round. Ages are whole seconds.
    isOwn = startData["session"] == os.getpid() or startData.get("host") == read_host() and (firstAge is None or firstAge + 2 >= taskAge)
    return processSessions, childNumbers, isOwn


def read_state(taskPath):
    """What the files of a task say now: its state, and the facts of its start and its end."""
    ## The lock is asked before the files are read: whatever a keeper wrote before it went is then seen.
    with open(taskPath + "/hold") as holdFile:
        try:
            ## Shared, so two readers never take each other for a keeper.
            fcntl.flock(holdFile, fcntl.LOCK_SH | fcntl.LOCK_NB)
            isAtWork = False
        except BlockingIOError:
            isAtWork = True
    startData = read_record(taskPath + "/started.json")
    endData = read_record(taskPath + "/end.json")
    startFacts = {"started": startData["started"]} if startData else {}
    if endData is not None:
        return {**startFacts, "state": "unknown", "reason": "how it ended cannot be read", **endData} if not endData else {**startFacts, **endData}
    stopData = read_record(taskPath + "/stop.json")
    if startData and not isAtWork:
        ## A stop that lost its keeper is at work until another one ended what is left.
        isAtWork = stopData is not None
        if not isAtWork:
            try:
                processSessions, childNumbers, isOwn = read_processes(startData)
                isAtWork = isOwn and processSessions.get(startData["process"]) == startData["session"]
            except (OSError, subprocess.SubprocessError, ValueError):
                ## Nobody can tell, so nothing is started beside it.
                isAtWork = True
    if isAtWork:
        return dict(startFacts, state="running")
    if startData is None:
        return {"state": "waiting"} if stopData is None else dict(stopData, state="stopped")
    ## A task that began and ended while this was read has its end by now.
    endData = read_record(taskPath + "/end.json")
    if endData:
        return {**startFacts, **endData}
    return dict(startFacts, state="unknown", reason="its processes are gone, and none wrote how it ended")


def read_task(taskPath):
    taskData = read_record(taskPath + "/task.json")
    if taskData is None:
        raise FileNotFoundError(taskPath)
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
        """The tasks that have not ended, in order, as pairs of path and state, each read when it is asked for. Entries of the others go."""
        for entryName in sorted(os.listdir(self.linePath + "/entries")):
            taskPath = "tasks/" + entryName.partition(".")[2]
            ## An entry is written before its task, so a put that was killed between the two leaves one without a task.
            taskState = read_state(taskPath) if os.path.isdir(taskPath) else {"state": "stopped"}
            if taskState["state"] in ("unknown", "stopped") and "ended" not in taskState and os.path.isdir(taskPath):
                write_end(taskPath, taskState["state"], reason=taskState.get("reason", ""))
            if taskState["state"] in ("waiting", "running"):
                yield taskPath, taskState["state"]
            else:
                os.unlink("%s/entries/%s" % (self.linePath, entryName))

    def settle_line(self):
        if self.lineData["way"] == "queue-latest":
            waitingPaths = [taskPath for taskPath, taskState in self.read_entries() if taskState == "waiting"]
            for olderPath in waitingPaths[:-1]:
                write_end(olderPath, "stopped", reason="replaced by %s" % os.path.basename(waitingPaths[-1]))
        ## A line of one at a time ends the walk at its first open task, however many wait behind it.
        for taskPath, taskState in self.read_entries():
            if taskState == "waiting":
                start_keeper(self.lineData["name"], taskPath)
            elif os.path.exists(taskPath + "/stop.json"):
                start_keeper(self.lineData["name"], taskPath, lockFlag=fcntl.LOCK_NB)
            if self.lineData["way"] != "parallel" and read_state(taskPath)["state"] in ("waiting", "running"):
                return


def start_keeper(lineName, taskPath, lockFlag=0):
    """Starts the keeper of a task with the lock of the task handed over. A keeper killed before the script began leaves the task waiting.
    With LOCK_NB it takes over a stop, and only where no keeper lives."""
    with open(taskPath + "/hold", "w") as holdFile:
        try:
            fcntl.flock(holdFile, fcntl.LOCK_EX | lockFlag)
            subprocess.Popen([sys.executable, "-B", os.path.abspath(__file__), "--keep", lineName, taskPath], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, pass_fds=[holdFile.fileno()], start_new_session=True)
        except OSError as startError:
            ## A stop is left for the next settling: an end would free the line beside what is still at work.
            if not lockFlag:
                write_end(taskPath, "failed", reason="could not start: %s" % startError)


def end_processes(startData):
    """Ends every process of the session of a start and all they started, but not the caller. Each is asked once, and killed after STOP_SECONDS."""
    killMoment = time.monotonic() + STOP_SECONDS
    ## Process number and its session: a number that came round to another process is not signalled.
    foundSessions = {}
    emptyScans = 0
    ## Twice, since a process may start another between the list and the look at its session.
    while emptyScans < 2:
        time.sleep(0.1)
        try:
            processSessions, childNumbers, isOwn = read_processes(startData)
        except (OSError, subprocess.SubprocessError, ValueError):
            ## No list is not an empty list.
            continue
        ## What was found stays found: a child that left the session has no parent to be found by once that is gone.
        openNumbers = [processNumber for processNumber, processSession in processSessions.items() if isOwn and processSession == startData["session"] or processSession == foundSessions.get(processNumber)]
        leftSessions = {}
        while openNumbers:
            processNumber = openNumbers.pop()
            if processNumber not in leftSessions:
                leftSessions[processNumber] = processSessions[processNumber]
                openNumbers.extend(childNumbers.get(processNumber, []))
        emptyScans = 0 if leftSessions else emptyScans + 1
        isLate = time.monotonic() > killMoment
        for processNumber in leftSessions:
            if isLate or processNumber not in foundSessions:
                try:
                    os.kill(processNumber, signal.SIGKILL if isLate else signal.SIGTERM)
                except (ProcessLookupError, PermissionError):
                    ## One of another account is waited for: the next task never starts beside it.
                    pass
        foundSessions = leftSessions


def keep_task(lineName, taskPath):
    ## The process that becomes the script writes its own number, so a script never runs unknown to the store.
    def write_start():
        write_record(taskPath + "/started.json", {"started": moment_now(), "process": os.getpid(), "session": os.getsid(0), "host": hostName}, isOnce=True)
        os.chdir(os.environ["MMDAPP"])

    exitStatus = None
    try:
        ## With a stop there already, it was stopped before it began or lost its keeper: nothing is run.
        if not os.path.exists(taskPath + "/stop.json"):
            hostName = read_host()
            taskData = read_record(taskPath + "/task.json")
            with open(taskPath + "/input", "rb") as inputFile, open(taskPath + "/output", "ab") as outputFile:
                scriptProcess = subprocess.Popen(taskData["words"], stdin=inputFile, stdout=outputFile, stderr=subprocess.STDOUT, env=dict(taskData["settings"], MDCI_TASK=taskData["id"]), preexec_fn=write_start)
            ## The keeper looks for the stop itself, so nobody signals a number that is only on record, and a stop outlives its caller.
            while exitStatus is None and not os.path.exists(taskPath + "/stop.json"):
                try:
                    exitStatus = scriptProcess.wait(timeout=0.5)
                except subprocess.TimeoutExpired:
                    pass
        stopData = read_record(taskPath + "/stop.json")
        if stopData is None:
            write_end(taskPath, "failed" if exitStatus else "done", status=exitStatus if exitStatus >= 0 else 128 - exitStatus)
        else:
            startData = read_record(taskPath + "/started.json")
            if startData:
                end_processes(startData)
            write_end(taskPath, "stopped", **stopData)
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
    return [lineName for lineName in sorted(os.listdir("lines")) if read_record("lines/%s/line.json" % lineName)]


def list_lines():
    lineRows = []
    for lineName in line_names():
        with LineChange(lineName) as lineChange:
            openTasks = list(lineChange.read_entries())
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
    lineChange = LineChange(lineName)
    newPath = "new/" + taskName
    os.makedirs(newPath)
    try:
        ## The input may come slowly, so it is taken before the lock of the line. The hold tells the removal that somebody is here.
        with open(newPath + "/hold", "x") as holdFile, open(newPath + "/input", "wb") as inputFile:
            fcntl.flock(holdFile, fcntl.LOCK_EX)
            shutil.copyfileobj(sys.stdin.buffer, inputFile)
            open(newPath + "/output", "x").close()
        with lineChange:
            lineChange.settle_line()
            if lineChange.lineData["way"] == "one-at-time":
                for busyPath, busyState in lineChange.read_entries():
                    raise RunnerRefusal("the line %s is at work on %s" % (lineName, os.path.basename(busyPath)))
            lineLimit = lineChange.lineData["limit"]
            if lineLimit and len(list(lineChange.read_entries())) >= lineLimit:
                raise RunnerRefusal("the line %s is full: it holds %d" % (lineName, lineLimit))
            write_record(newPath + "/task.json", dict(taskFacts, id=taskName, kind="action", line=lineName, asked=moment_now(), words=putWords[1:], settings={settingName: os.environ[settingName] for settingName in KEPT_SETTINGS if settingName in os.environ}))
            entryNumber = max([int(entryName.partition(".")[0]) for entryName in os.listdir(lineChange.linePath + "/entries")], default=0) + 1
            open("%s/entries/%08d.%s" % (lineChange.linePath, entryNumber, taskName), "x").close()
            os.rename(newPath, "tasks/" + taskName)
            lineChange.settle_line()
    finally:
        shutil.rmtree(newPath, ignore_errors=True)
    print(taskName)


def read_tasks(taskNames):
    taskRows = []
    for taskName in sorted(taskNames):
        try:
            taskRows.append(read_task("tasks/" + taskName))
        except FileNotFoundError:
            ## removed while the list was read
            pass
    return taskRows


def list_tasks():
    print(json.dumps(read_tasks(os.listdir("tasks")), ensure_ascii=False))


def page_tasks(countText, olderThan="", *namedTasks):
    if not re.fullmatch("[1-9][0-9]{0,5}", countText):
        raise RunnerRefusal("the size of a page is a number, 1 or more: %s" % countText)
    allNames = sorted(os.listdir("tasks"))
    pageNames = [taskName for taskName in allNames if not olderThan or taskName < olderThan]
    nextTask = pageNames[-int(countText)] if len(pageNames) > int(countText) else None
    wantedNames = set(namedTasks)
    if not olderThan:
        for lineName in line_names():
            wantedNames.update(entryName.partition(".")[2] for entryName in os.listdir("lines/%s/entries" % lineName))
    print(json.dumps({"tasks": read_tasks(wantedNames.intersection(allNames).union(pageNames[-int(countText):])), "next": nextTask}, ensure_ascii=False))


def show_task(taskName):
    print(json.dumps(read_task(task_folder(taskName)), ensure_ascii=False))


def show_output(taskName, positionText):
    taskPath = task_folder(taskName)
    if not re.fullmatch("-?[0-9]{1,18}", positionText):
        raise RunnerRefusal("a position is a number of bytes: %s" % positionText)
    ## The state is read first: what is written after it is found by the next call.
    isAtWork = read_state(taskPath)["state"] in ("waiting", "running")
    with open(taskPath + "/output", "rb") as outputFile:
        startPosition = int(positionText) if int(positionText) >= 0 else max(0, os.fstat(outputFile.fileno()).st_size + int(positionText))
        outputFile.seek(startPosition)
        pieceBytes = outputFile.read(PIECE_BYTES)
        isMore = isAtWork or bool(outputFile.read(1))
    positionFacts = {}
    if int(positionText) < 0:
        ## Counted from the end, it may fall inside a character: the piece begins at the next one, and says where that is.
        startPosition += len(pieceBytes) - len(pieceBytes.lstrip(bytes(range(0x80, 0xC0))))
        pieceBytes = pieceBytes.lstrip(bytes(range(0x80, 0xC0)))
        positionFacts = {"position": startPosition}
    ## A character cut in two by the end of the piece is left for the next one.
    pieceDecoder = codecs.getincrementaldecoder("utf-8")("replace")
    pieceText = pieceDecoder.decode(pieceBytes, final=not isMore)
    print(json.dumps({"text": pieceText, "next": startPosition + len(pieceBytes) - len(pieceDecoder.getstate()[0]), "isMore": isMore, **positionFacts}, ensure_ascii=False))


def settle_lines():
    for lineName in line_names():
        with LineChange(lineName) as lineChange:
            lineChange.settle_line()


def stop_task(taskName, stopReason="stopped"):
    taskPath = task_folder(taskName)
    lineName = read_record(taskPath + "/task.json").get("line", "")
    with LineChange(lineName) as lineChange:
        stateName = read_state(taskPath)["state"]
        if stateName not in ("waiting", "running"):
            raise RunnerRefusal("the task has ended: it is %s" % stateName)
        write_record(taskPath + "/stop.json", {"reason": stopReason}, isOnce=True)
        ## Nobody starts it under this lock, and the walk of the line may end before it.
        if stateName == "waiting":
            write_end(taskPath, "stopped", reason=stopReason)
    ## The keeper ends it, and another takes the place of one that is gone. After the end the settling starts the next task.
    isRunning = True
    while isRunning:
        with LineChange(lineName) as lineChange:
            isRunning = read_state(taskPath)["state"] == "running"
            if isRunning:
                start_keeper(lineName, taskPath, lockFlag=fcntl.LOCK_NB)
            lineChange.settle_line()
        time.sleep(0.2 if isRunning else 0)
    show_task(taskName)


def remove_tasks(hoursText):
    if not re.fullmatch("[1-9][0-9]{0,5}", hoursText):
        raise RunnerRefusal("the age is a number of hours, 1 or more: %s" % hoursText)
    ## One removal at a time.
    fcntl.flock(os.open("new", os.O_RDONLY), fcntl.LOCK_EX)
    ## Writes the ends that are owed, and takes ended tasks out of their lines.
    settle_lines()
    oldestMoment = time.time() - int(hoursText) * 3600
    for taskName in os.listdir("tasks"):
        try:
            isOld = os.path.getmtime("tasks/%s/end.json" % taskName) < oldestMoment
        except FileNotFoundError:
            continue
        if isOld:
            ## Out of the list in one step, so nobody reads half a task.
            os.rename("tasks/" + taskName, "new/" + taskName)
            shutil.rmtree("new/" + taskName)
    ## What killed calls left half made. The day covers a put before and after it holds its folder.
    leftMoment = min(oldestMoment, time.time() - 24 * 3600)
    for leftName in os.listdir("new"):
        try:
            if os.path.getmtime("new/" + leftName) < leftMoment:
                with open("new/%s/hold" % leftName, "a") as holdFile:
                    fcntl.flock(holdFile, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    shutil.rmtree("new/" + leftName)
        except (BlockingIOError, FileNotFoundError):
            ## somebody is here, or was and went on
            pass


RUNNER_OPERATIONS = {
    "--line-set": (set_line, 2, 3), "--line-list": (list_lines, 0, 0), "--lines-settle": (settle_lines, 0, 0),
    "--task-put": (put_task, 2, None), "--task-list": (list_tasks, 0, 0), "--task-page": (page_tasks, 1, None), "--task-read": (show_task, 1, 1), "--task-output": (show_output, 2, 2),
    "--task-stop": (stop_task, 1, 2), "--tasks-remove": (remove_tasks, 1, 1),
    "--keep": (keep_task, 2, 2),
}


try:
    operationName, *operationWords = sys.argv[1:] or [""]
    if operationName not in RUNNER_OPERATIONS:
        raise RunnerRefusal("no such operation: %s" % operationName)
    operationFunction, leastWords, mostWords = RUNNER_OPERATIONS[operationName]
    if len(operationWords) < leastWords or mostWords is not None and len(operationWords) > mostWords:
        raise RunnerRefusal("%s: a wrong number of words, see --help" % operationName)
    ## Every path below is relative to the store.
    os.makedirs(os.environ["MMDAPP"] + "/.local/source-runner", mode=0o700, exist_ok=True)
    os.chdir(os.environ["MMDAPP"] + "/.local/source-runner")
    for folderName in ("lines", "tasks", "new"):
        os.makedirs(folderName, exist_ok=True)
    operationFunction(*operationWords)
except RunnerRefusal as refusalError:
    print("⛔ ERROR: DistroSourceRunner: %s" % refusalError, file=sys.stderr)
    sys.exit(10)
