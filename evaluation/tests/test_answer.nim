## ------------------------------------------------------------------
## Answer tests <- the four ways to build one, and that a failure never reads ok
## ------------------------------------------------------------------

import std/unittest

import ../../src/protocols/containers/answer
import runePragmas

type
  Header = object
    n: int

suite "answer":
  # {.testKind: tkUnit, covers: "answer".}
  test "answer(v) is ok and holds v":
    var
      a: Answer[int] = answer(5)
    check a.ok
    check a.value == 5
    check a.err == ""

  # {.testKind: tkEdgeCase, covers: "refuse".}
  test "refuse with an empty reason still fails and says so":
    var
      a: Answer[int] = refuse[int]("")
    check not a.ok
    check a.value == 0
    check a.err == "refused without a reason"

  # {.testKind: tkUnit, covers: "passOn".}
  test "passOn carries the reason to another type":
    var
      h: Answer[Header] = refuse[Header]("header too short")
      s: Answer[string] = passOn[string, Header](h)
    check not s.ok
    check s.err == "header too short"

proc oldStyle(good: bool): tuple[ok: bool, bytes: seq[byte], err: string] =
  ## A routine not yet changed to Answer.
  if not good:
    return (ok: false, bytes: @[], err: "bad")
  result = (ok: true, bytes: @[1'u8, 2], err: "")

suite "fromTuple":
  # {.testKind: tkUnit, covers: "fromTuple".}
  test "an (ok, X, err) tuple becomes an Answer with X as its value":
    var
      a: Answer[seq[byte]] = fromTuple(oldStyle(true))
      b: Answer[seq[byte]] = fromTuple(oldStyle(false))
    check a.ok and a.value == @[1'u8, 2] and a.err == ""
    check not b.ok and b.err == "bad"

  # {.testKind: tkUnit, covers: "fromTuple".}
  test "an Answer passes through unchanged":
    var
      a: Answer[int] = fromTuple(answer(7))
    check a.ok and a.value == 7
