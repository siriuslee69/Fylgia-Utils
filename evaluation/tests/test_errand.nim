# ============================================================
# | Fylgia Crew and Errand Tests                             |
# | -> threads are used again, nobody waits who must not     |
# ============================================================

import std/[asyncdispatch, atomics, monotimes, os, strutils, times, unittest]
import runePragmas
import ../../src/protocols/containers/answer
import ../../src/protocols/threads/[auto_thread, errand, errand_async]

type
  Tally = object
    ## now/peak: jobs at work, and the most there ever were. done: finished ones.
    now, peak, done: Atomic[int]

proc countOne(p: pointer, i: int) {.nimcall, gcsafe, role: actor.} =
  ## p: a Tally. i: not looked at.
  var
    T = cast[ptr Tally](p)
    n: int = T.now.fetchAdd(1) + 1
    top: int = T.peak.load()
  while n > top and not T.peak.compareExchange(top, n):
    discard
  sleep(1)
  discard T.now.fetchAdd(-1)
  discard T.done.fetchAdd(1)

proc residentMb(): int {.role: dataFetcher.} =
  ## How much memory this program holds; 0 where the system does not say.
  result = 0
  if fileExists("/proc/self/status"):
    for l in lines("/proc/self/status"):
      if l.startsWith("VmRSS"):
        result = parseInt(l.splitWhitespace()[1]) div 1024

proc block300(c, i: int): seq[byte] {.role: helper.} =
  ## c: bytes. i: makes the sizes differ, as real answers do.
  result = newSeq[byte](c + i * 64)

proc plus(c, i: int): int {.role: math.} =
  result = c + i

proc outer(c, i: int): int {.role: math.} =
  ## A call inside a job, on every number.
  result = 0
  for v in parallelRange(20, i, plus):
    result = result + v

proc slowLen(s: var string): int {.role: helper.} =
  sleep(150)
  s.add("!")
  result = s.len

proc refuses(s: var string): int {.role: helper.} =
  raise newException(ValueError, "no " & s)

proc napFor(ms: var int): int {.role: helper.} =
  sleep(ms)
  result = ms

suite "crew":
  # {.testKind: tkProperty, covers: "runIndexed, crewSize".}
  test "calling again and again starts no more threads, and memory levels off":
    var
      keep: seq[seq[byte]] = @[]
      early, late: int = 0
    for r in 0 ..< 200:
      keep = parallelRange(64, 300_000, block300)
      if r == 100:
        early = residentMb()
    late = residentMb()
    check keep.len == 64
    check crewSize() < threadLimit()
    check late <= early + early div 2

  # {.testKind: tkProperty, covers: "runIndexed".}
  test "calls inside jobs end, and are right":
    for r in 0 ..< 50:
      for i, v in parallelRange(40, 0, outer):
        check v == 190 + 20 * i

suite "errand":
  # {.testKind: tkUnit, covers: "startErrand, isOver, finish".}
  test "the caller goes on at once; the bag comes back changed":
    var
      start: MonoTime = getMonoTime()
      e: Errand[string, int] = startErrand("abc", slowLen)
    check fylgiaSerial or inMilliseconds(getMonoTime() - start) < 100
    check fylgiaSerial or not e.isOver
    check e.finish().value == 4
    check e.isOver
    check e.bag == "abc!"

  # {.testKind: tkEdgeCase, covers: "finish".}
  test "an error comes home as an answer":
    var
      got = startErrand("way", refuses).finish()
    check not got.ok
    check got.err == "no way"

  # {.testKind: tkProperty, covers: "startErrand".}
  test "errands run side by side, and runners are used again":
    var
      E: seq[Errand[int, int]] = @[]
      start: MonoTime = getMonoTime()
      hired: int = 0
    for i in 0 ..< 10:
      E.add(startErrand(100, napFor))
    for e in E:
      check e.finish().value == 100
    check fylgiaSerial or inMilliseconds(getMonoTime() - start) < 600
    hired = runnerCount()
    for i in 0 ..< 200:
      check startErrand(0, napFor).finish().ok
    check runnerCount() == hired

  # {.testKind: tkEdgeCase, covers: "startErrand".}
  test "more errands than runners wait in line, none is lost":
    var
      E: seq[Errand[int, int]] = @[]
    for i in 0 ..< runnerMax * 3:
      E.add(startErrand(2, napFor))
    for e in E:
      check e.finish().value == 2
    check runnerCount() <= runnerMax

  # {.testKind: tkEdgeCase, covers: "startErrand".}
  test "an errand nobody asks about is waited for, not cut off":
    for i in 0 ..< 20:
      discard startErrand("dropped", slowLen)
      break
    check startErrand(1, napFor).finish().ok

suite "awayFromLoop":
  # {.testKind: tkUnit, covers: "awayFromLoop".}
  test "the loop turns while the job runs":
    var
      turns: int = 0
      ends: bool = false
    proc count() {.async.} =
      while not ends:
        await sleepAsync(5)
        turns = turns + 1
    proc job() {.async.} =
      var got = await awayFromLoop("abcd", slowLen)
      check got.value == 5
      ends = true
    waitFor(job() and count())
    check fylgiaSerial or turns > 10

  # {.testKind: tkEdgeCase, covers: "awayFromLoop".}
  test "an error arrives in err, and many at once all come back":
    proc many() {.async.} =
      var F: seq[Future[Answer[int]]] = @[]
      for i in 0 ..< 100:
        F.add(awayFromLoop(1, napFor))
      for f in F:
        check (await f).value == 1
      check (await awayFromLoop("x", refuses)).err == "no x"
    waitFor(many())

suite "a call with a limit of its own":
  # {.testKind: tkEdgeCase, covers: "runIndexed".}
  test "no more jobs at once than the call allows, and every job is done":
    var
      T: Tally = Tally()
      E: seq[string] = runIndexed(60, countOne, addr T, most = 3)
    check E.len == 60
    check T.done.load() == 60
    check T.peak.load() <= 3
