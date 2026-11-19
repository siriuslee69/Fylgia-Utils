## ------------------------------------------------------------------
## Intake tests <- Bounded, Who, Admitted, and that the shortcut does not compile
## ------------------------------------------------------------------
##
##   suite       what it holds down
##   ----------  ---------------------------------------------------------------
##   "bounded"   a number inside its limit passes; every edge outside is refused,
##               the refusal names the limit; negative and huge unsigned values
##   "who"       one customer, one name; an IPv4 sender written two ways; a key
##               never equals an address
##   "admitted"  the proofs are ordered; the note keeps who, how and when
##   "refused"   the compiler rejects building one of these by hand

import std/[tables, unittest, strutils]

import ../../src/protocols/intake/bounded
import ../../src/protocols/intake/who
import ../../src/protocols/intake/admitted
import runePragmas

suite "bounded":
  var
    L: Limit = limit("chunks", 100, 1)
    r: BoundedResult = (false, default(Bounded), "")

  # {.testKind: tkUnit, covers: "bounded".}
  test "a number inside the limit passes, both ends included":
    r = bounded(1, L)
    check r.ok
    check r.value.toInt == 1
    r = bounded(100, L)
    check r.ok
    check r.value.toInt == 100

  # {.testKind: tkEdgeCase, covers: "bounded".}
  test "one below and one above are refused, and the text names the limit":
    r = bounded(0, L)
    check not r.ok
    check "chunks" in r.err
    check "outside 1 .. 100" in r.err
    r = bounded(101, L)
    check not r.ok

  # {.testKind: tkEdgeCase, covers: "bounded".}
  test "a negative number and the largest unsigned one are refused":
    check not bounded(-1, L).ok
    check not bounded(int64.low, L).ok
    check not bounded(uint64.high, L).ok
    check not bounded(0xFFFF_FFFF'u32, L).ok
    check bounded(7'u8, L).ok

  # {.testKind: tkEdgeCase, covers: "limit".}
  test "a limit built backwards is raised, so the call cannot fail":
    var
      odd: Limit = limit("odd", 3, 10)
    check odd.most == 10
    check odd.least == 10
    check limit("neg", 5, -4).least == 0

  # {.testKind: tkUnit, covers: "boundedSeq|boundedString|items".}
  test "the checked number sizes a sequence, a string and a loop":
    var
      b: Bounded = bounded(5, L).value
      count: int = 0
    check boundedSeq[byte](b).len == 5
    check boundedString(b).len == 5
    for i in b:
      count = count + i + 1
    check count == 15
    check $b == "5"

suite "who":

  # {.testKind: tkRegression, covers: "whoOfAddress", pins: "an IPv6 customer owns 2^64 addresses".}
  test "two addresses of one IPv6 line are one sender":
    check whoOfAddress("2001:db8:1:2::1") == whoOfAddress("2001:db8:1:2:f:f:f:f")
    check whoOfAddress("2001:db8:1:2::1") != whoOfAddress("2001:db8:1:3::1")

  # {.testKind: tkRegression, covers: "whoOfAddress", pins: "::ffff: and the plain form were two senders".}
  test "an IPv4 sender written both ways is one sender":
    check whoOfAddress("203.0.113.7") == whoOfAddress("::ffff:203.0.113.7")
    check $whoOfAddress("::ffff:203.0.113.7") == "203.0.113.7"

  # {.testKind: tkEdgeCase, covers: "whoOfKey|whoOfAddress".}
  test "a key never equals an address, and text that is no address stands for itself":
    check whoOfKey([1'u8, 2, 3]) != whoOfAddress("010203")
    check $whoOfKey([0xAB'u8, 0x01]) == "k:ab01"
    check whoOfKey([1'u8]).isKey
    check not whoOfAddress("203.0.113.7").isKey
    check $whoOfAddress("not an address") == "not an address"

  # {.testKind: tkUnit, covers: "hash".}
  test "a table keyed by Who counts the customer, not the address":
    var
      seen: CountTable[Who] = initCountTable[Who]()
    seen.inc(whoOfAddress("2001:db8:1:2::1"))
    seen.inc(whoOfAddress("2001:db8:1:2::2"))
    seen.inc(whoOfAddress("203.0.113.7"))
    check seen[whoOfAddress("2001:db8:1:2::9")] == 2
    check seen.len == 2

suite "admitted":

  # {.testKind: tkUnit, covers: "admit|atLeast".}
  test "the note keeps who, how and when, and the proofs are ordered":
    var
      a: Admitted = admit(whoOfAddress("203.0.113.7"), prKey, 1500'u64)
    check a.who == whoOfAddress("203.0.113.7")
    check a.how == prKey
    check a.atMs == 1500'u64
    check a.atLeast(prCookie)
    check a.atLeast(prKey)
    check not a.atLeast(prPinned)

suite "refused":

  # {.testKind: tkProperty, covers: "Bounded|Who|Admitted".}
  test "the shortcut does not compile outside the module":
    check not compiles(Bounded(n: 5))
    check not compiles(Who(key: "x"))
    check not compiles(Admitted(how: prPinned))
    check not compiles(newSeq[byte](bounded(3, limit("x", 9)).value))
