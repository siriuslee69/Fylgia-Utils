## crc32 <- the published value, and the same sum however the input is cut

import std/unittest
import runePragmas
import ../../src/protocols/math/crc32

suite "crc32":
  # {.testKind: tkUnit, covers: "crc32".}
  test "published value, and nothing":
    check crc32("123456789".toOpenArrayByte(0, 8)) == 0xCBF43926'u32
    check crc32([]) == 0'u32

  # {.testKind: tkProperty, covers: "crc32".}
  test "in pieces it is the same as at once":
    var
      A: seq[byte] = newSeq[byte](100)
      i: int = 0
    while i < A.len:
      A[i] = byte(i * 37 and 255)
      i = i + 1
    for cut in 0 .. A.len:
      check crc32(A.toOpenArray(cut, A.high), crc32(A.toOpenArray(0, cut - 1))) == crc32(A)
