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
