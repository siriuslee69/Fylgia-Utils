# ===========================================
# | Fylgia Utils - Byte Helpers              |
# |-----------------------------------------|
# | Basic byte/string conversions and tools.|
# ===========================================

import std/strutils
import ./le_bytes
import runePragmas

export le_bytes

type
  ByteSeq* = seq[byte]

proc copyBytes*(value: ByteSeq): ByteSeq {.role: helper.} =
  ## Return a shallow copy of a byte sequence.
  var
    outSeq: ByteSeq = @[]
    i: int = 0
  outSeq.setLen(value.len)
  i = 0
  while i < value.len:
    outSeq[i] = value[i]
    i = i + 1
  result = outSeq

proc splitLinesBytes*(value: ByteSeq): seq[string] {.role: parser.} =
  ## Convert bytes to string and split into trimmed lines.
  var
    s0: string = ""
  s0 = bytesToString(value)
  result = s0.splitLines

proc appendBytes*(bs: var ByteSeq, A: openArray[byte]): void {.role: helper.} =
  ## Append raw bytes from an open array.
  var
    i: int = 0
  while i < A.len:
    bs.add(A[i])
    i = i + 1

proc appendLabel*(bs: var ByteSeq, s: string): void {.role: helper.} =
  ## Append an ASCII label prefixed by its uint32 little-endian length.
  var
    i: int = 0
  appendU32Le(bs, uint32(s.len))
  while i < s.len:
    bs.add(uint8(ord(s[i])))
    i = i + 1
