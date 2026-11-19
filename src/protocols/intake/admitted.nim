## ------------------------------------------------------------------
## admitted <- a sender that has shown it is who it says (class 2: BEFORE PROOF)
## ------------------------------------------------------------------
##
## Def. 1 (admitted): a note, made at the door, that a sender passed a proof, and
##   which proof. Only `admit` makes one (its fields are private).
## Def. 2 (door): the routine that CHECKS a proof and then calls `admit`. It is
##   the only place that may. Otter's OPEN DOOR finding refuses a call to `admit`
##   from a routine that is not tagged `door`.
## Def. 3 (doored type): a table or a session that a stranger's datagram could
##   change. It carries `tag: "doored"`, and Otter refuses any routine with a
##   `var` parameter of that type that takes no `Admitted`.
##
##   stranger ──▶ cheap door: size, rate, cookie ─── allocates nothing
##                   │ passed
##                   ▼
##             the door routine (tag "door") ── checks the proof ── admit(...)
##                   │ Admitted
##                   ▼
##             routines that take an `Admitted` may touch a session or a table
##
## The proofs are ordered, weakest first, so a routine can ask for more than a
## cookie: `a.atLeast(prKey)`.
##   prCookie    the sender answered a challenge sent to its own address
##   prKey       it showed it holds a key (a finished handshake)
##   prPinned    the key is on our list of trusted keys

import runePragmas
import ./who

type
  Proof* = enum
    prCookie, prKey, prPinned

  Admitted* {.role: preparedData.} = object
    ## Private fields: `Admitted(who: w)` does not compile outside this module.
    who: Who
    how: Proof
    atMs: uint64

proc admit*(w: Who, how: Proof, nowMs: uint64): Admitted
    {.role: actor, tag: "door".} =
  ## w: the sender. how: the proof that WAS checked. nowMs: when. Call only
  ## after the check; this routine trusts its caller by design.
  result.who = w
  result.how = how
  result.atMs = nowMs

proc who*(a: Admitted): Who {.role: parser, inline.} =
  ## a: the sender that was admitted.
  result = a.who

proc how*(a: Admitted): Proof {.role: parser, inline.} =
  ## a: the proof that was checked.
  result = a.how

proc atMs*(a: Admitted): uint64 {.role: parser, inline.} =
  ## a: when the sender was admitted.
  result = a.atMs

proc atLeast*(a: Admitted, p: Proof): bool {.role: parser, inline.} =
  ## a/p: the admission is at least as strong as `p`.
  result = ord(a.how) >= ord(p)
