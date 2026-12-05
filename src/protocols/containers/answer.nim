## ------------------------------------------------------------------
## answer <- did it work, and if so, what came out
## ------------------------------------------------------------------
##
## Def. 1 (answer): what a routine hands back to its caller. `ok` says if it
##   worked, `value` is what came out, `err` says why not.
##
##   var r: Answer[Shard] = readShard(bytes)
##   if not r.ok:
##     echo r.err            # "shard body too short"
##     return
##   use(r.value)
##
## An Answer stays inside one program. It has no byte layout and is never
## written to a socket or a file. A reply to another machine is a record of
## its own (role preparedData).
##
## Role: none of its own. An Answer[T] has the role of T.
##
##   built with           ok     value       err
##   -------------------  -----  ----------  -------------------------
##   answer(v)            true   v           ""
##   refuse[T]("why")     false  default(T)  "why"
##   refuse[T]("")        false  default(T)  "refused without a reason"
##   passOn[T](other)     false  default(T)  other.err
##
## A failed Answer never reads ok, even with an empty reason.

import runePragmas

type
  Answer*[T] = object
    ## ok: it worked. value: what came out (default when not ok).
    ## err: why it did not work; empty when it did.
    ok*: bool
    value*: T
    err*: string

proc answer*[T](v: T): Answer[T] {.role: helper, inline.} =
  ## v: what came out. A successful Answer.
  result = Answer[T](ok: true, value: v, err: "")

proc refuse*[T](why: string): Answer[T] {.role: helper, inline.} =
  ## why: the reason. A failed Answer; an empty reason still fails.
  ##   refuse[Shard]("too short")
  result = Answer[T](ok: false, value: default(T), err: why)
  if why.len == 0:
    result.err = "refused without a reason"

proc passOn*[T, U](a: Answer[U]): Answer[T] {.role: helper, inline.} =
  ## a: a failed Answer of another type. Its reason, as an Answer[T].
  ##   var h: Answer[Header] = readHeader(A)
  ##   if not h.ok: return passOn[Shard, Header](h)
  result = refuse[T](a.err)
