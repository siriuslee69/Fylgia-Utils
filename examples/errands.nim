## ------------------------------------------------------------------
## errands <- a long job runs elsewhere; this thread goes on
## ------------------------------------------------------------------
##
##   Run:  nim c -r examples/errands.nim     (or: nimble runExamples)
##
##   this thread    start ── tick ── tick ── tick ── finish: 5000050000
##   a runner              └─ adds up 1 .. 100000, slowly ─┘

import std/os
import runePragmas
import ../src/protocols/containers/answer
import ../src/protocols/threads/errand

proc addUp(n: var int): int {.role: math.} =
  ## n: the bag; here one number.
  result = 0
  for i in 1 .. n:
    result = result + i
  sleep(50)

proc main() {.role: orchestrator.} =
  var
    e: Errand[int, int] = startErrand(100_000, addUp)
    ticks: int = 0
    got: Answer[int] = Answer[int]()
  while not e.isOver:
    ticks = ticks + 1
    sleep(5)
  got = e.finish()
  echo "sum ", got.value, "; this thread did ", ticks, " other things meanwhile"

when isMainModule:
  main()
