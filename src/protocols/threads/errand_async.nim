# ============================================================
# | Fylgia Errand, awaited                                   |
# | -> a long job inside a program built on asyncdispatch    |
# ============================================================
#
#   proc answerGuest(c: AsyncSocket) {.async.} =
#     var got = await awayFromLoop(path, readWhole)     other guests are served meanwhile
#     if got.ok:
#       await c.send(got.value)
#
# An async program has ONE thread that goes round and serves everybody. A slow routine
# (a big file, a hash, a database) called there stops all of them. Here it goes to a
# runner (errand.nim), and the loop is woken when it is over:
#
#   loop ── awayFromLoop ─▶ runner: f(bag)
#   loop serves others          │
#   loop ◀── event ─────────────┘   the Future is completed, on the loop's own thread

import std/asyncdispatch
import runePragmas
import ../containers/answer
import ./errand

proc ring(p: pointer) {.nimcall, gcsafe, raises: [], role: actor, tag: "threads".} =
  ## p: the loop's event. Runs on the runner.
  try:
    {.cast(gcsafe).}:
      cast[AsyncEvent](p).trigger()
  except Exception:
    discard

proc awayFromLoop*[C, R](bag: sink C, f: proc(c: var C): R {.nimcall.}):
    Future[Answer[R]] {.role: orchestrator, tag: "threads".} =
  ## bag/f: as for `startErrand`. The answer; an error of the job is in its `err`.
  var
    event: AsyncEvent = newAsyncEvent()
    e: Errand[C, R] = nil
    done: Future[Answer[R]] = newFuture[Answer[R]]("awayFromLoop")
  addEvent(event, proc(fd: AsyncFD): bool {.gcsafe.} =
    done.complete(e.finish())
    event.unregister()
    event.close()
    result = true)
  e = startErrand(bag, f, ring, cast[pointer](event))
  result = done
