## ------------------------------------------------------------------
## answer <- did it work, and if so, what came out
## ------------------------------------------------------------------
##
## Def. 1 (Answer[T]): what a routine hands back when something comes out.
##   `ok` says if it worked, `value` is what came out, `err` says why not.
## Def. 2 (Outcome): the same without a value: `ok` and `err`.
##
##   proc loadShard(path: string): Answer[Shard] =
##     var
##       A: seq[byte] = @[]
##     A = readFileBytes(path).orReturn       a failed step ends the routine here
##     checkSize(A).orReturn("the shard: ")   its reason goes up, with this in front
##     if A[0] != 7:
##       return failed("not a shard")         the routine's own refusal
##     result = answer(Shard(body: A))
##
## The first line of the body does the work of these four:
##
##   got = readFileBytes(path)
##   if not got.ok:
##     return refuse[Shard](got.err)
##   A = got.value
##
##   to say                    write                       in a routine that gives
##   ------------------------  --------------------------  -------------------------
##   it worked, here it is     result = answer(v)          Answer[T]
##   it worked                 result = succeeded()        Outcome
##   it did not work           return failed("why")        anything with ok and err
##   go on only if it worked   x = call().orReturn         anything with ok and err
##   the same, by exception    x = call().orRaise(IOError) anything
##   a failure to keep in a    refuse[T]("why")            --
##     variable
##
## ⚠️ `orReturn` and `orRaise` LEAVE the routine they stand in; the names say so.
##    After `x = call().orReturn`, x is the value itself, not an Answer.
## ⚠️ `failed` and `orReturn` hand back a FRESH result: what the routine had put
##    into `result` before is dropped. A routine that must hand back what it got so
##    far together with the reason sets `result.err` and returns.
##
## A failure never reads ok, even with an empty reason (it then says
## "refused without a reason"). An empty `err` is never the sign that it worked.
##
## An Answer stays inside one program. It has no byte layout and is never
## written to a socket or a file. A reply to another machine is a record of
## its own (role preparedData). Role: none of its own; an Answer[T] has the role of T.

import std/typetraits

import runePragmas

type
  Answer*[T] = object
    ## ok: it worked. value: what came out (default when not ok).
    ## err: why it did not work; empty when it did.
    ok*: bool
    value*: T
    err*: string

  Outcome* = tuple[ok: bool, err: string]
    ## Did it work, and if not, why. A plain pair, so any routine that hands back
    ## `tuple[ok: bool, err: string]` hands back an Outcome.

## ------------------------------ building ------------------------------

proc answer*[T](v: T): Answer[T] {.role: helper, inline.} =
  ## v: what came out. A successful Answer.
  result = Answer[T](ok: true, value: v, err: "")

proc succeeded*(): Outcome {.role: helper, inline.} =
  ## An Outcome that worked.
  result = (true, "")

proc failureOf*[R](T: typedesc[R], why: string): R {.role: helper, inline.} =
  ## T: any type with `ok` and `err`. why: the reason. A T that failed.
  ## Routines use `failed` or `refuse`, which are built on this.
  when not compiles(default(R).ok) or not compiles(default(R).err):
    {.error: "a routine that uses failed/orReturn must hand back something with " &
      "`ok` and `err`: Answer[T] or Outcome".}
  else:
    result = default(R)
    result.err = why
    if why.len == 0:
      result.err = "refused without a reason"

template failed*(why: string): untyped =
  ## why: the reason. This routine's own result, failed: `return failed("too short")`.
  failureOf(typeof(result), why)

proc failedIf*(why: string): Outcome {.role: helper, inline.} =
  ## why: a problem somebody noted, "" when there was none. For a text kept in a
  ## state (`box.err`); a routine that checks something hands back an Outcome itself.
  if why.len == 0:
    result = succeeded()
  else:
    result = (false, why)

proc refuse*[T](why: string): Answer[T] {.role: helper, inline.} =
  ## why: the reason. A failed Answer[T], for a place that is not the routine's
  ## result (there `failed` needs no type): `var a: Answer[int] = refuse[int]("not asked")`
  result = failureOf(Answer[T], why)

## ------------------------ going on, or leaving ------------------------

template orReturn*[T](a: Answer[T], before: string = ""): T =
  ## a: a call that may have failed. Its value; or this routine ends here, failed
  ## for the same reason. before: text put in front of that reason.
  var got: Answer[T] = a
  if not got.ok:
    return failureOf(typeof(result), before & got.err)
  move(got.value)

template orReturn*(a: Outcome, before: string = "") =
  ## a/before: the same for a call that hands back no value.
  var got: Outcome = a
  if not got.ok:
    return failureOf(typeof(result), before & got.err)

template orRaise*[T](a: Answer[T], E: typedesc[CatchableError], before: string = ""): T =
  ## a: a call that may have failed. Its value; or the error E is raised with the
  ## reason, `before` in front of it.
  var got: Answer[T] = a
  if not got.ok:
    raise newException(E, before & got.err)
  move(got.value)

template orRaise*(a: Outcome, E: typedesc[CatchableError], before: string = "") =
  ## a/E/before: the same for a call that hands back no value.
  var got: Outcome = a
  if not got.ok:
    raise newException(E, before & got.err)

## -------------------------- from older code ---------------------------

proc passOn*[T, U](a: Answer[U]): Answer[T] {.role: helper, inline.} =
  ## a: a failed Answer of another type. Its reason, as an Answer[T].
  ##   var h: Answer[Header] = readHeader(A)
  ##   if not h.ok: return passOn[Shard, Header](h)
  result = refuse[T](a.err)

proc fromTuple*[T: tuple](t: T): auto {.role: helper, inline.} =
  ## t: an (ok, X, err) tuple handed back by a routine that was not yet
  ## changed to Answer (often one in another repository). The same as an
  ## Answer. X must be the middle field; ok and err are read by name.
  ##   var k: Answer[seq[byte]] = fromTuple(parseKey(A))   # parseKey: tuple
  static:
    doAssert tupleLen(T) == 3, "fromTuple takes an (ok, X, err) tuple"
  result = Answer[typeof(t[1])](ok: t.ok, value: t[1], err: t.err)

proc fromTuple*[T](a: Answer[T]): Answer[T] {.role: helper, inline.} =
  ## a: an Answer already. Unchanged: a caller that wrapped a tuple keeps
  ## compiling once the routine it calls hands back an Answer itself.
  result = a
