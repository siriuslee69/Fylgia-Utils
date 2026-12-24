# ============================================================
# | Fylgia Errand                                            |
# | -> one long job away from the thread that must not wait  |
# ============================================================
#
#   proc load(path: var string): int = readFile(path).len
#
#   var e = startErrand("big.bin", load)      comes back at once
#   ... draw the window, answer other people ...
#   if e.isOver:                               never waits
#     got = e.finish()                         Answer[int]; an error is in got.err
#
# Def. 1: an *errand* is one job with its own copy of what it needs (the *bag*).
# The bag travels with the job and comes back with it:
#
#     your thread                         runner thread
#     ───────────                         ─────────────
#     bag ── startErrand ───────────────▶ f(bag)
#     (must not look into the bag)        may change it
#     isOver = true  ◀─────────────────── done
#     finish() ─▶ the answer; `e.bag` may be read again
#
# parallelMap or errand?
#
#     many small jobs, and I wait for all of them      parallelMap (auto_thread.nim)
#     one long job, and I must NOT wait                errand
#
# Def. 2: a *runner* is a thread that runs errands. Runners are kept and used again,
# like the crew (crew.nim says why), but they are not the crew: a download that takes
# an hour must not take a seat from somebody's parallelMap. A free runner is taken, or
# a new one started, up to `runnerMax`; after that errands wait in a line, first come,
# first served.
#
# ⚠ What the caller promises: nothing in the bag is a `ref` that the caller still uses.
#   Plain values, strings and seqs are right.
# ⚠ An errand that is dropped is waited for, because its bag would vanish under it.
#   Ask it to stop first: give the bag a `ptr Atomic[bool]`, or a time limit.

import std/atomics
import runePragmas
import ../containers/answer
import ./crew

when not fylgiaSerial:
  import std/locks

const
  runnerMax* = 64
    ## No more errands than this at the same moment; the rest wait in line.

type
  Slip = object
    ## What a runner knows about an errand. It lies inside the errand.
    ## over: written last by the runner. tell: called on the runner after that.
    go: proc(p: pointer) {.nimcall, gcsafe.}
    arg: pointer
    over: bool
    seen: Atomic[bool]
    tell: proc(p: pointer) {.nimcall, gcsafe, raises: [].}
    tellArg: pointer
    next: ptr Slip

  ErrandObj[C, R] {.role: truthState.} = object
    bag*: C
      ## Def. 1. Not to be touched between startErrand and finish.
    f: proc(c: var C): R {.nimcall.}
    got: Answer[R]
    slip: Slip
    out0: bool
      ## it was handed to a runner and not waited for yet

  Errand*[C, R] = ref ErrandObj[C, R]

when not fylgiaSerial:
  var
    gate: Lock = default(Lock)
    wake: Cond = default(Cond)
      ## an errand waits in line
    done: Cond = default(Cond)
      ## an errand is over
    first, last: ptr Slip = nil
    waiting: int = 0
    idle: int = 0
    runners: array[runnerMax, Thread[void]] = default(array[runnerMax, Thread[void]])
    hired: int = 0

  initLock(gate)
  initCond(wake)
  initCond(done)

  proc takeSlip(): ptr Slip {.role: actor, tag: "threads".} =
    ## Sleeps until an errand waits in line.
    acquire(gate)
    idle = idle + 1
    while first == nil:
      wait(wake, gate)
    result = first
    first = result.next
    if first == nil:
      last = nil
    waiting = waiting - 1
    idle = idle - 1
    release(gate)

  proc closeSlip(s: ptr Slip) {.role: actor, tag: "threads".} =
    ## s: gone as soon as the gate is released; `tell` runs before that.
    acquire(gate)
    s.over = true
    s.seen.store(true)
    if s.tell != nil:
      s.tell(s.tellArg)
    broadcast(done)
    release(gate)

  proc runnerLife() {.thread, role: orchestrator, tag: "threads".} =
    var
      s: ptr Slip = nil
    {.cast(gcsafe).}:
      while true:
        s = takeSlip()
        s.go(s.arg)
        when declared(GC_runOrc):
          GC_runOrc()
        closeSlip(s)

  proc standInLine(s: ptr Slip): bool {.role: actor, tag: "threads".} =
    ## false: not one runner could be started; the caller has to do it himself.
    acquire(gate)
    if idle <= waiting and hired < runnerMax:
      try:
        createThread(runners[hired], runnerLife)
        hired = hired + 1
      except ResourceExhaustedError:
        discard
    result = hired > 0
    if result:
      if last == nil:
        first = s
      else:
        last.next = s
      last = s
      waiting = waiting + 1
      signal(wake)
    release(gate)

  proc awaitSlip(s: ptr Slip) {.role: actor, tag: "threads".} =
    acquire(gate)
    while not s.over:
      wait(done, gate)
    release(gate)

proc runnerCount*(): int {.role: parser, tag: "threads".} =
  ## How many runners were ever started. It grows only when all are busy.
  when fylgiaSerial:
    result = 0
  else:
    acquire(gate)
    result = hired
    release(gate)

proc `=destroy`[C, R](e: var ErrandObj[C, R]) {.role: actor.} =
  ## An errand nobody waited for: its bag must outlive the runner's work.
  when not fylgiaSerial:
    if e.out0:
      awaitSlip(addr e.slip)
      e.out0 = false
  `=destroy`(e.bag)
  `=destroy`(e.got)

proc runErrand[C, R](p: pointer) {.nimcall, gcsafe, role: orchestrator,
    tag: "threads".} =
  ## p: the errand. Runs on a runner; an error becomes the answer.
  var
    e: ptr ErrandObj[C, R] = cast[ptr ErrandObj[C, R]](p)
  {.cast(gcsafe).}:
    try:
      e.got = answer(e.f(e.bag))
    except Exception as x:
      e.got = refuse[R](if x.msg.len > 0: x.msg else: $x.name)

proc startErrand*[C, R](bag: sink C, f: proc(c: var C): R {.nimcall.},
    tell: proc(p: pointer) {.nimcall, gcsafe, raises: [].} = nil,
    tellArg: pointer = nil): Errand[C, R] {.role: orchestrator, tag: "threads".} =
  ## bag: what the job needs. f: the job; a routine of its own, no closure.
  ## tell/tellArg: called on the runner when the job is over, to wake a loop that sleeps
  ##   (errand_async.nim does). It must be short: every other errand waits for it.
  ## Without threads the job is done when this returns.
  var
    alone: bool = true
  new(result)
  result.bag = bag
  result.f = f
  result.slip.go = runErrand[C, R]
  result.slip.arg = addr result[]
  result.slip.tell = tell
  result.slip.tellArg = tellArg
  when not fylgiaSerial:
    result.out0 = true
    alone = not standInLine(addr result.slip)
    result.out0 = not alone
  if alone:
    runErrand[C, R](addr result[])
    result.slip.seen.store(true)
    if tell != nil:
      tell(tellArg)

proc isOver*[C, R](e: Errand[C, R]): bool {.role: parser, tag: "threads".} =
  ## Is the job done, well or not? Never waits.
  result = e.slip.seen.load()

proc finish*[C, R](e: Errand[C, R]): Answer[R] {.role: actor, tag: "threads".} =
  ## Waits when it is not over yet. What the job gave, once; or its error.
  when not fylgiaSerial:
    if e.out0:
      awaitSlip(addr e.slip)
      e.out0 = false
  result = move(e.got)
