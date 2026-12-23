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

## ------------------------- leaving with a failure -------------------------

type
  Reply = object
    ## A record of its own that also says ok and err.
    ok: bool
    n: int
    err: string

var
  calls: int = 0

proc half(n: int): Answer[int] =
  ## n: an even number, or a refusal.
  calls = calls + 1
  if n mod 2 != 0:
    return failed("odd")
  result = answer(n div 2)

proc small(n: int): Outcome =
  if n > 100:
    return failed("too big")
  result = succeeded()

proc quarter(n: int): Answer[string] =
  ## Two steps that may fail, each on one line; the type changes on the way.
  var
    a: int = 0
  small(n).orReturn
  a = half(n).orReturn
  a = half(a).orReturn("second half: ")
  result = answer($a)

proc intoReply(n: int): Reply =
  result.n = half(n).orReturn
  result.ok = true

proc intoOutcome(n: int): Outcome =
  discard half(n).orReturn
  result = succeeded()

proc listOf[T](x: T, n: int): Answer[seq[T]] =
  ## `failed` and `orReturn` inside a generic routine.
  if n < 0:
    return failed("negative")
  for i in 0 ..< half(n).orReturn:
    result.value.add(x)
  result.ok = true

proc raising(n: int): int =
  small(n).orRaise(IOError)
  result = half(n).orRaise(ValueError, "cannot halve: ")

suite "failed, orReturn, orRaise":
  # {.testKind: tkUnit, covers: "orReturn".}
  test "the value comes out when every step worked":
    check quarter(12) == answer("3")

  # {.testKind: tkUnit, covers: "orReturn".}
  test "the first step that fails ends the routine with its reason":
    check not quarter(7).ok
    check quarter(7).err == "odd"
    check quarter(200).err == "too big"

  # {.testKind: tkUnit, covers: "orReturn".}
  test "a prefix says which step it was":
    check quarter(6).err == "second half: odd"

  # {.testKind: tkUnit, covers: "failed".}
  test "failed fits every result that has ok and err":
    check intoReply(8) == Reply(ok: true, n: 4)
    check intoReply(3) == Reply(err: "odd")
    check intoOutcome(4) == succeeded()
    check intoOutcome(3) == (false, "odd")
    check listOf("x", 6).value == @["x", "x", "x"]
    check listOf("x", 5).err == "odd"
    check listOf("x", -2).err == "negative"

  # {.testKind: tkEdgeCase, covers: "failed|orReturn".}
  test "a failure with an empty reason still fails, and says so":
    proc mute(): Outcome = failed("")
    proc passed(): Answer[int] =
      Outcome((false, "")).orReturn
      result = answer(1)
    check mute() == (false, "refused without a reason")
    check not passed().ok
    check passed().err == "refused without a reason"

  # {.testKind: tkUnit, covers: "failedIf".}
  test "a noted problem becomes a failure, no problem a success":
    check failedIf("disk full") == (false, "disk full")
    check failedIf("") == succeeded()

  # {.testKind: tkEdgeCase, covers: "orReturn".}
  test "the call behind orReturn runs once":
    calls = 0
    discard intoReply(8)
    discard intoReply(3)
    check calls == 2

  # {.testKind: tkUnit, covers: "orRaise".}
  test "orRaise raises the named error with the reason":
    check raising(10) == 5
    expect IOError:
      discard raising(300)
    try:
      discard raising(9)
      check false
    except ValueError as e:
      check e.msg == "cannot halve: odd"
