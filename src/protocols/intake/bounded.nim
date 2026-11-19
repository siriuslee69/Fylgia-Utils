## ------------------------------------------------------------------
## bounded <- a number a stranger sent, after it was checked (class 1: NUMBERS)
## ------------------------------------------------------------------
##
## Def. 1 (outside number): a number that came from bytes or text someone else
##   wrote: a length, a count, a depth, a wait time.
## Def. 2 (limit): a NAME and the most (and least) that name may be. The name
##   goes into the refusal, so a log line says which limit was hit.
## Def. 3 (bounded): an outside number that passed `bounded`. Only `bounded` can
##   make one: the number inside is private, so `Bounded(n: 5)` does not compile
##   anywhere else.
##
##   outside number ──▶ bounded(x, limit) ──┬─ ok ──▶ Bounded ──▶ boundedSeq,
##                                          │                      boundedString,
##                                          │                      `for i in b`
##                                          └─ refused: the text names the limit
##
## The rule for code that reads strangers: an outside number never sizes a
## sequence, ends a loop or sets a timer. A `Bounded` does. Otter's OUTSIDE NUMBER
## finding reads the source for the places where a number from a reader reaches
## `newSeq`, `setLen`, a loop bound or a sleep without having passed through
## `bounded` or an explicit refusing comparison first.
##
## Example: examples/intake_decoder.nim

import runePragmas

type
  Limit* {.role: configurator.} = object
    ## name: what is limited. least/most: both ends allowed.
    name*: string
    least*: int64
    most*: int64

  Bounded* {.role: preparedData.} = object
    ## A checked number. `n` is private on purpose.
    n: int

  BoundedResult* = tuple[ok: bool, value: Bounded, err: string]

proc limit*(name: string, most: int64, least: int64 = 0): Limit
    {.role: configurator.} =
  ## name/most/least: a named limit. A `most` below `least` is raised to it,
  ## so the call itself cannot fail.
  result.name = name
  result.least = if least < 0: 0 else: least
  result.most = if most < result.least: result.least else: most

proc refuseText(x: string, L: Limit): string {.role: helper.} =
  ## x: the number as text. L: the limit it broke.
  result = L.name & " " & x & " is outside " & $L.least & " .. " & $L.most

proc bounded*[T: SomeInteger](x: T, L: Limit): BoundedResult
    {.role: sanitizer.} =
  ## x: an outside number of any integer type. L: its limit. A negative number is
  ## refused, so an unsigned value cannot sneak in as a huge one or the other way.
  var
    u: uint64 = 0
  result.ok = false
  when T is SomeSignedInt:
    if x < 0:
      result.err = refuseText($x, L)
      return
  u = uint64(x)
  if u < uint64(L.least) or u > uint64(L.most):
    result.err = refuseText($x, L)
    return
  result.ok = true
  result.value.n = int(u)

proc toInt*(b: Bounded): int {.role: parser, inline.} =
  ## b: the checked number, as a plain int, for arithmetic that cannot exceed it.
  result = b.n

proc boundedSeq*[T](b: Bounded): seq[T] {.role: helper.} =
  ## b: how many. A sequence of that many default values: the only way a decoder
  ## sizes one from a number of its input.
  result = newSeq[T](b.n)

proc boundedString*(b: Bounded): string {.role: helper.} =
  ## b: how many. A string of that many zero bytes.
  result = newString(b.n)

iterator items*(b: Bounded): int =
  ## b: counts 0 .. b-1, so `for i in b:` runs as often as the limit allows.
  var
    i: int = 0
  while i < b.n:
    yield i
    i = i + 1

proc `$`*(b: Bounded): string {.role: helper.} =
  ## b: the number, for a log line.
  result = $b.n
