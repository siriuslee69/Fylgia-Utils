## ------------------------------------------------------------------
## intake_decoder <- how a decoder reads what a stranger sent
## ------------------------------------------------------------------
##
##   Run:  nimble runExamples          (or: nim c -r examples/intake_decoder.nim)
##
##   A stranger sends:   [count: 2 bytes] [count entries of 2 bytes each]
##
##        stranger's bytes
##               │
##               ▼
##     ┌── bounded() ──┐    the number is checked against a NAMED limit; only the
##     │  Bounded      │    result may size memory or end a loop
##     └───────┬───────┘
##             ▼
##     boundedSeq / `for i in b`      cannot be asked for more than the limit
##
##   Who the sender is comes from `whoOfAddress`: one name for one customer, so a
##   cap "per sender" cannot be walked around with a second address of the same
##   customer.

import ../src/protocols/intake/bounded
import ../src/protocols/intake/who
import runePragmas

const
  entryLimit: Limit = limit("entries", 1000)
    ## One name for the limit; the error text says WHICH limit was hit.

proc readU16(A: openArray[byte], i: int): int {.role: parser.} =
  ## A/i: two bytes, big end first. 0 when they are not there.
  result = 0
  if i >= 0 and i + 1 < A.len:
    result = (int(A[i]) shl 8) or int(A[i + 1])

proc decodeEntries(A: openArray[byte]): tuple[ok: bool, E: seq[int],
    err: string] {.role: parser.} =
  ## A: the datagram. The count is the stranger's number: it is checked
  ## BEFORE it sizes anything.
  var
    c: BoundedResult = (false, default(Bounded), "")
  c = bounded(readU16(A, 0), entryLimit)
  if not c.ok:
    result.err = c.err
    return
  if A.len < 2 + 2 * c.value.toInt:
    result.err = "datagram shorter than its own count"
    return
  result.E = boundedSeq[int](c.value)
  for k in c.value:
    result.E[k] = readU16(A, 2 + 2 * k)
  result.ok = true

when isMainModule:
  var
    honest: seq[byte] = @[0'u8, 2, 0, 7, 0, 9]
    greedy: seq[byte] = @[0xFF'u8, 0xFF]
    a: tuple[ok: bool, E: seq[int], err: string] = decodeEntries(honest)
    b: tuple[ok: bool, E: seq[int], err: string] = decodeEntries(greedy)
  echo "honest: ", a.ok, " ", a.E
  echo "greedy: ", b.ok, " (", b.err, ")"
  echo "one customer, two addresses: ",
    whoOfAddress("2001:db8:1:2::1") == whoOfAddress("2001:db8:1:2:f:f:f:f")
  echo "an IPv4 sender, written two ways: ",
    whoOfAddress("203.0.113.7") == whoOfAddress("::ffff:203.0.113.7")
