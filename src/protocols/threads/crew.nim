# ============================================================
# | Fylgia Crew                                              |
# | -> threads that are started once and used again and again |
# ============================================================
#
# Def. 1: a *board* is one list of numbered jobs with a counter:
#
#     counter: 0 1 2 3 4 5 6 7 ...       <- one number per job
#               ▲   ▲     ▲
#     caller ───┘   │     │              each hand takes the next
#     helper 1 ─────┘     │              free number, runs that job,
#     helper 2 ───────────┘              and comes back for more
#
# Def. 2: the *crew* is the set of helper threads. A helper is started the
# first time it is needed and never ends; between boards it sleeps.
#
#     caller                       helper (asleep)
#     ──────                       ───────────────
#     hangs its board up ────────▶ wakes, sits down at the board
#     takes jobs itself            takes jobs
#     no number left               no number left, gets up ──▶ asleep
#     waits for those still seated
#     goes on
#
# Why helpers never end: starting threads costs more than most calls do. Measured on 32
# cores, a call with 64 tiny jobs: 290 microseconds with new threads each time, 33 with
# the crew. So even short work is worth sharing out, and a server that calls this for
# each request does not start and end thousands of threads.
#
# A caller never waits for a helper to come. It works through the whole board
# itself when nobody does, so a call inside a job cannot get stuck.

import std/[atomics, cpuinfo, os, strutils]
import runePragmas

const
  fylgiaSerial*: bool = defined(fylgiaNoThreads) or
    not compileOption("threads")
    ## true -> no thread is ever started; every job runs on the caller.
  crewMax* = 256
    ## No more helpers than this, whatever the limit says.

when not fylgiaSerial:
  import std/locks

type
  JobRun* = proc(p: pointer, i: int) {.nimcall, gcsafe.}
    ## p: what the caller handed over. i: the number of the job.

  JobBoard {.role: truthState, expectedCount: [0, 64], lifeCycle: lcJob.} = object
    ## Def. 1. It lives in the caller's own routine; `below` makes the list of boards
    ## that still want hands. seats: helpers that may still sit down. seated: those
    ## working on it now.
    run: JobRun
    arg: pointer
    n: int
    next: Atomic[int]
    errors: ptr UncheckedArray[string]
    seats, seated: int
    below: ptr JobBoard

var
  limitNow: Atomic[int] = default(Atomic[int])
    ## how many threads may work at once; 0 until it is first read

# ---- the budget ------------------------------------------------------

proc setThreadLimit*(n: int) {.role: configurator, tag: "threads".} =
  ## n: how many threads may work at once, the caller included.
  ## Below 1 counts as 1, which runs everything one after another.
  limitNow.store(clamp(n, 1, crewMax + 1))

proc limitFromOutside(): int {.role: sanitizer, tag: "threads".} =
  ## FYLGIA_THREADS when it is a number above 0, else one per processor core.
  result = countProcessors()
  try:
    result = max(1, parseInt(getEnv("FYLGIA_THREADS", $result).strip()))
  except ValueError:
    discard

proc threadLimit*(): int {.role: configurator, tag: "threads".} =
  ## The budget, read once from outside.
  result = limitNow.load()
  if result == 0:
    setThreadLimit(limitFromOutside())
    result = limitNow.load()

# ---- working on a board ----------------------------------------------

proc runOne(B: ptr JobBoard, i: int) {.role: actor, tag: "threads".} =
  ## B: the board   i: the job to run. A failure is written into the
  ## job's own slot, so two failing jobs never write the same place.
  try:
    B.run(B.arg, i)
  except Exception as e:
    B.errors[i] = (if e.msg.len > 0: e.msg else: $e.name)

proc work(B: ptr JobBoard) {.role: actor, tag: "threads".} =
  ## B: the board. Takes the next free number until none is left.
  var
    i: int = B.next.fetchAdd(1)
  while i < B.n:
    runOne(B, i)
    i = B.next.fetchAdd(1)

# ---- the crew ----------------------------------------------------------

when not fylgiaSerial:
  var
    gate: Lock = default(Lock)
      ## held for every look at the values below and at a board's seats
    wake: Cond = default(Cond)
      ## a board wants hands
    left: Cond = default(Cond)
      ## a helper got up from a board
    boards: ptr JobBoard = nil
    helpers: array[crewMax, Thread[void]] = default(array[crewMax, Thread[void]])
    hired: int = 0
    busy: int = 0
      ## helpers seated at any board

  initLock(gate)
  initCond(wake)
  initCond(left)

  proc openBoard(): ptr JobBoard {.role: parser, tag: "threads".} =
    ## The gate is held. A board with a free seat, or nil.
    if busy >= threadLimit() - 1:
      return nil
    result = boards
    while result != nil and result.seats == 0:
      result = result.below

  proc sitDown(): ptr JobBoard {.role: actor, tag: "threads".} =
    ## Sleeps until a board has a seat, and takes it.
    acquire(gate)
    result = openBoard()
    while result == nil:
      wait(wake, gate)
      result = openBoard()
    result.seats = result.seats - 1
    result.seated = result.seated + 1
    busy = busy + 1
    release(gate)

  proc getUp(B: ptr JobBoard) {.role: actor, tag: "threads".} =
    ## B: may be gone the moment the gate is released; not touched after that.
    acquire(gate)
    B.seated = B.seated - 1
    busy = busy - 1
    broadcast(left)
    signal(wake)
    release(gate)

  proc settleOwnMemory() {.role: actor, inline, tag: "threads".} =
    ## Garbage in rings is looked for now, on the thread that made it: the caller may
    ## free what the jobs handed back as soon as this helper has got up.
    when declared(GC_runOrc):
      GC_runOrc()

  proc helperLife() {.thread, role: orchestrator, tag: "threads".} =
    ## One helper, for as long as the program runs.
    var
      B: ptr JobBoard = nil
    {.cast(gcsafe).}:
      while true:
        B = sitDown()
        work(B)
        settleOwnMemory()
        getUp(B)

  proc hire(n: int) {.role: actor, tag: "threads".} =
    ## n: how many helpers there must be. The gate is held. A machine that gives no more
    ## threads is no failure: the caller works alone.
    try:
      while hired < min(n, crewMax):
        createThread(helpers[hired], helperLife)
        hired = hired + 1
    except ResourceExhaustedError:
      discard

  proc hangUp(B: ptr JobBoard, seats: int) {.role: actor, tag: "threads".} =
    acquire(gate)
    hire(min(threadLimit() - 1, busy + seats))
    B.seats = seats
    B.below = boards
    boards = B
    for i in 0 ..< seats:
      signal(wake)
    release(gate)

  proc takeDown(B: ptr JobBoard) {.role: actor, tag: "threads".} =
    ## B: leaves the list, so nobody new sits down; then we wait for those seated.
    var
      at: ptr ptr JobBoard = addr boards
    acquire(gate)
    while at[] != B:
      at = addr at[].below
    at[] = B.below
    while B.seated > 0:
      wait(left, gate)
    release(gate)

  proc crewSize*(): int {.role: parser, tag: "threads".} =
    ## How many helpers were ever started. It stops growing at the limit.
    acquire(gate)
    result = hired
    release(gate)
else:
  proc crewSize*(): int {.role: parser, tag: "threads".} =
    result = 0

proc runIndexed*(n: int, run: JobRun, arg: pointer, most: int = crewMax): seq[string] {.
    role: orchestrator, tag: "threads".} =
  ## n: how many jobs   run: called once per job number, with `arg`.
  ## most: no more threads than this on THIS call, for jobs that each hold much memory.
  ## The error of every job, by number; "" for a job that went fine.
  var
    board: JobBoard = JobBoard(run: run, arg: arg, n: n)
    seats: int = min(min(n, most), threadLimit()) - 1
  result = newSeq[string](max(0, n))
  if n <= 0:
    return
  board.errors = cast[ptr UncheckedArray[string]](addr result[0])
  when not fylgiaSerial:
    if seats > 0:
      hangUp(addr board, seats)
  work(addr board)
  when not fylgiaSerial:
    if seats > 0:
      takeDown(addr board)
