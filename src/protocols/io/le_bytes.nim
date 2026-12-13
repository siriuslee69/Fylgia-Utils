## ======================================================================
## | LE Bytes <- numbers, texts and sized fields as bytes, in one place   |
## |--------------------------------------------------------------------|
## |   a number     its smallest byte first      300 = 2C 01            |
## |   a field      its length first, then it    "hi" = 02 00 68 69     |
## |                                             (length in 2 bytes)    |
## ======================================================================
##
## Two ways to read and write, for two kinds of record:
##
##   fixed places    appendU16Le  appendU32Le  appendU64Le
##                   readU16Le(A, o)  readU32Le(A, o)  readU64Le(A, o)
##   one after the   addLE(A, v, bytes)      takeLE(A, o, bytes)
##   other, o moves  addSized(A, B, width)   takeSized / takeText
##                                           takeCount(A, o, width, least)
##
## A length somebody else wrote is never trusted: `take...` raises ValueError
## when a number or a field reaches past the end. Every decoder catches that
## and answers "malformed". The `read...` routines take a place the caller has
## already checked.

import std/strutils

import runePragmas

# ------------------------------------------------------------- text and hex

proc stringToBytes*(s: string): seq[byte] {.role: helper, tag: "wire".} =
  ## s: its bytes, one for each character; no change of encoding.
  var
    i: int = 0
  result = newSeq[byte](s.len)
  while i < s.len:
    result[i] = byte(ord(s[i]))
    i = i + 1

proc readText*(A: openArray[byte], o, n: int): string {.role: parser, tag: "wire".} =
  ## A/o/n: the `n` bytes from `o` on as text. The caller has checked `n`.
  var
    i: int = 0
  result = newString(n)
  while i < n:
    result[i] = char(A[o + i])
    i = i + 1

proc bytesToString*(A: openArray[byte]): string {.role: helper, tag: "wire".} =
  ## A: the same bytes as text.
  result = readText(A, 0, A.len)

proc hexOf*(A: openArray[byte]): string {.role: helper, tag: "wire".} =
  ## A: two lower-case hex digits for each byte.
  for x in A:
    result.add(toHex(x, 2).toLowerAscii())

proc unhex*(s: string): seq[byte] {.role: parser, tag: "wire".} =
  ## s: an even number of hex digits. Raises ValueError on anything else.
  var
    i: int = 0
  if s.len mod 2 != 0:
    raise newException(ValueError, "hex text has an odd number of digits")
  while i < s.len:
    if s[i] notin HexDigits or s[i + 1] notin HexDigits:
      raise newException(ValueError, "hex text holds a character that is no hex digit")
    result.add(byte(parseHexInt(s[i .. i + 1])))
    i = i + 2

# ------------------------------------------------ numbers at a fixed place

proc appendU16Le*(A: var seq[byte], v: uint16) {.role: dataWriter, tag: "wire".} =
  ## A/v: v as two bytes.
  A.add(byte(v and 0xff'u16))
  A.add(byte(v shr 8))

proc appendU32Le*(A: var seq[byte], v: uint32) {.role: dataWriter, tag: "wire".} =
  ## A/v: v as four bytes.
  A.appendU16Le(uint16(v and 0xffff'u32))
  A.appendU16Le(uint16(v shr 16))

proc appendU64Le*(A: var seq[byte], v: uint64) {.role: dataWriter, tag: "wire".} =
  ## A/v: v as eight bytes.
  A.appendU32Le(uint32(v and 0xffff_ffff'u64))
  A.appendU32Le(uint32(v shr 32))

proc readU16Le*(A: openArray[byte], o: int): uint16 {.role: parser, tag: "wire".} =
  ## A/o: the number in the two bytes at `o`.
  result = uint16(A[o]) or (uint16(A[o + 1]) shl 8)

proc readU32Le*(A: openArray[byte], o: int): uint32 {.role: parser, tag: "wire".} =
  ## A/o: the number in the four bytes at `o`.
  result = uint32(readU16Le(A, o)) or (uint32(readU16Le(A, o + 2)) shl 16)

proc readU64Le*(A: openArray[byte], o: int): uint64 {.role: parser, tag: "wire".} =
  ## A/o: the number in the eight bytes at `o`.
  result = uint64(readU32Le(A, o)) or (uint64(readU32Le(A, o + 4)) shl 32)

# --------------------------------------------------- one after the other

proc addLE*(A: var seq[byte], v: uint64, n: int) {.role: dataWriter, inline,
    tag: "wire".} =
  ## A/v/n: v in `n` bytes, 1 to 8.
  var
    i: int = 0
  while i < n:
    A.add(byte((v shr (8 * i)) and 255'u64))
    i = i + 1

proc takeLE*(A: openArray[byte], o: var int, n: int): uint64 {.role: parser,
    tag: "wire".} =
  ## A/o/n: the number in the `n` bytes at `o`; o moves past them. Raises
  ## ValueError when they are not all there.
  var
    i: int = 0
  if o < 0 or n > A.len - o:
    raise newException(ValueError, "message is short")
  while i < n:
    result = result or (uint64(A[o + i]) shl (8 * i))
    i = i + 1
  o = o + n

proc takeCount*(A: openArray[byte], o: var int, width, least: int): int {.role: sanitizer,
    tag: "wire".} =
  ## A/o/width: how many things follow, written in `width` bytes; o moves past
  ## it. least: the fewest bytes one of them has, 1 or more.
  ##
  ## Raises ValueError when that many cannot fit into what is left, so a count
  ## a stranger wrote never makes a loop longer than the message it came in.
  var
    n: uint64 = takeLE(A, o, width)
  if n > uint64((A.len - o) div max(1, least)):
    raise newException(ValueError, "message counts more than it holds")
  result = int(n)

proc takeBytes*(A: openArray[byte], o: var int, n: int): seq[byte] {.role: parser,
    tag: "wire".} =
  ## A/o/n: the `n` bytes at `o`; o moves past them. Raises ValueError when they
  ## are not all there.
  if o < 0 or n < 0 or n > A.len - o:
    raise newException(ValueError, "message is short")
  result = @(A.toOpenArray(o, o + n - 1))
  o = o + n

proc addSized*(A: var seq[byte], B: openArray[byte], width: int) {.role: dataWriter,
    tag: "wire".} =
  ## A/B/width: B with its length in `width` bytes in front. Raises ValueError
  ## when B is longer than that many bytes can say.
  if width < 8 and uint64(B.len) >= (1'u64 shl (8 * width)):
    raise newException(ValueError, "field is too long for its length bytes")
  A.addLE(uint64(B.len), width)
  A.add(B)

proc addSized*(A: var seq[byte], s: string, width: int) {.role: dataWriter, inline,
    tag: "wire".} =
  ## A/s/width: the same for text.
  A.addSized(toOpenArrayByte(s, 0, s.len - 1), width)

proc takeSized*(A: openArray[byte], o: var int, width: int): seq[byte] {.role: parser,
    tag: "wire".} =
  ## A/o/width: one field at `o`; o moves past it. Raises ValueError when its
  ## length reaches past the end.
  var
    n: uint64 = takeLE(A, o, width)
  if n > uint64(A.len - o):
    raise newException(ValueError, "message is short")
  result = takeBytes(A, o, int(n))

proc takeText*(A: openArray[byte], o: var int, width: int): string {.role: parser,
    inline, tag: "wire".} =
  ## A/o/width: one field at `o`, as text.
  result = bytesToString(takeSized(A, o, width))
