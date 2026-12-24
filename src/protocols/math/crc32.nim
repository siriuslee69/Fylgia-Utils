## ------------------------------------------------------------------
## crc32 <- the check sum of zip, PNG, gzip and git packs
## ------------------------------------------------------------------
##
## A check sum finds damage, not intent: anyone can make bytes with a wanted
## sum. Eight bytes are taken per step, each looked up in a table of its own
## (table k says what a byte does when k more bytes follow it).
##
##   crc32(bytes)                 the whole at once
##   crc32(more, crc32(first))    in pieces: the sum so far goes in again
##
## Example 1: crc32("123456789") = 0xCBF43926

import runePragmas

type
  CrcTables = array[8, array[256, uint32]]

proc makeTables(): CrcTables {.compileTime, role: helper.} =
  ## What each byte does to the sum, for 0 to 7 bytes behind it.
  var
    i: int = 0
    k: int = 0
    c: uint32 = 0
  while i < 256:
    c = uint32(i)
    for bit in 0 .. 7:
      c = (if (c and 1) != 0: (c shr 1) xor 0xEDB88320'u32 else: c shr 1)
    result[0][i] = c
    i = i + 1
  k = 1
  while k < 8:
    for j in 0 .. 255:
      c = result[k - 1][j]
      result[k][j] = (c shr 8) xor result[0][int(c and 255)]
    k = k + 1

const
  crcTables: CrcTables = makeTables()

proc crc32*(A: openArray[byte], before: uint32 = 0): uint32 {.role: math.} =
  ## A: bytes. before: the sum of what came before them (0: nothing did).
  var
    c: uint32 = not before
    i: int = 0
    d: uint32 = 0
  while i + 8 <= A.len:
    c = c xor (uint32(A[i]) or (uint32(A[i + 1]) shl 8) or
      (uint32(A[i + 2]) shl 16) or (uint32(A[i + 3]) shl 24))
    d = uint32(A[i + 4]) or (uint32(A[i + 5]) shl 8) or
      (uint32(A[i + 6]) shl 16) or (uint32(A[i + 7]) shl 24)
    c = crcTables[7][int(c and 255)] xor crcTables[6][int((c shr 8) and 255)] xor
      crcTables[5][int((c shr 16) and 255)] xor crcTables[4][int(c shr 24)] xor
      crcTables[3][int(d and 255)] xor crcTables[2][int((d shr 8) and 255)] xor
      crcTables[1][int((d shr 16) and 255)] xor crcTables[0][int(d shr 24)]
    i = i + 8
  while i < A.len:
    c = (c shr 8) xor crcTables[0][int((c xor uint32(A[i])) and 255)]
    i = i + 1
  result = not c
