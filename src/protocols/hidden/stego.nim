## ------------------------------------------------------------------
## stego <- messages hidden in the pixels of a picture: find them,
##          read them, write one
## ------------------------------------------------------------------
##
## A pixel is four numbers, red, green, blue and see-through, each 0..255.
## Changing the LAST bit of a number changes the colour by 1 in 255: no eye
## sees it. Eight such last bits make one byte of a hidden message.
##
##   pixel 1           pixel 2           pixel 3
##   R    G    B       R    G    B       R    G   ...
##   1101_0110 ... the last bit of each, read in a fixed order:
##   0    1    1       0    1    0       0    1         -> 0110 1001 = 'i'
##
## Def. 1 (slot): one place a bit can hide: one bit of one colour number.
## Def. 2 (pattern): which slots are used, in which order. Tools differ
##   here, so a reader tries all of them:
##
##   pattern           slots                                  used by
##   ────────────────  ─────────────────────────────────────  ─────────────────────
##   spLsbRgb          last bit of R, G, B; rows first        most LSB tools, zsteg
##                                                            "b1,rgb,lsb,xy"
##   spLsbRgba         last bit of R, G, B, A                 tools that use alpha
##   spLsbRed/Green/   last bit of ONE colour                 stegano "red", zsteg
##     Blue                                                   "b1,r", "b1,g", "b1,b"
##   spLsb2Rgb         last TWO bits of R, G, B               zsteg "b2,rgb"
##   spLsbRgbColumns   last bit of R, G, B; columns first     zsteg "...,yx"
##   spLsbKeyed        last bit of R, G, B, every k-th slot   this file, with a
##                     from a start; k and the start come     password: without it
##                     from a password                        the order is not known
##
## Def. 3 (bit order): whether the first bit read is the HIGH bit of a byte
##   (msbFirst) or the low one. Both are tried when reading.
##
## Def. 4 (container): what the bits say once they are bytes.
##
##   container     bytes                                         confidence
##   ────────────  ────────────────────────────────────────────  ──────────
##   scAtlas       "ATSG" 1 kind length(4, BE) message crc(4)    100 (crc ok)
##                 kind 0 = message, 1 = watermark
##   scLength      "12:hello world!" (digits, colon, text)       80
##                 (python stegano)
##   scFile        a known file starts there (PNG, ZIP, PDF...)  70
##   scText        readable text from the first byte on          50
##
## Writing always uses scAtlas, so the reader can check every byte (crc).
## A watermark is the same container with kind 1: an owner or author line.
##
## None of this is encryption: anybody who tries all patterns reads the
## message (except spLsbKeyed, whose order needs the password). LSB data
## survives only LOSSLESS files (PNG, BMP, WebP lossless): saving as JPEG
## destroys it. JPEG hiding tools (steghide, outguess, jsteg) work in the
## JPEG's own numbers and are not read here.
##
## Example:
##
##   var P: Pixels = Pixels(w: 640, h: 480, rgba: pictureBytes)
##   discard P.embed("hello", spLsbRgb)                 # write
##   for hit in scanStego(P): echo hit.pattern, " ", hit.text
##   echo readAtlas(P, spLsbRgb).value.text             # "hello"

import std/strutils
import runePragmas
import ../containers/answer

type
  StegoPattern* = enum
    spLsbRgb = "lsb-rgb"
    spLsbRgba = "lsb-rgba"
    spLsbRed = "lsb-red"
    spLsbGreen = "lsb-green"
    spLsbBlue = "lsb-blue"
    spLsb2Rgb = "lsb2-rgb"
    spLsbRgbColumns = "lsb-rgb-columns"
    spLsbKeyed = "lsb-keyed"

  StegoContainer* = enum
    scAtlas = "atlas"
    scLength = "length-prefixed"
    scFile = "file"
    scText = "text"

  StegoKind* = enum
    mkMessage = "message"
    mkWatermark = "watermark"

  Pixels* {.role: rawData, expectedCount: [0, 4], lifeCycle: lcJob.} = object
    ## a picture as numbers: w x h pixels, 4 bytes each (R, G, B, A), rows first
    w*, h*: int
    rgba*: seq[byte]

  StegoHit* {.role: preparedData, expectedCount: [0, 32], lifeCycle: lcJob.} = object
    ## something that looks like a hidden message
    pattern*: StegoPattern
    msbFirst*: bool
    container*: StegoContainer
    kind*: StegoKind
    confidence*: int      ## 0 .. 100, see Def. 4
    text*: string         ## the message as safe text (cut at PreviewChars)
    bytes*: int           ## how long the message is
    note*: string         ## "PNG file", "crc does not match", ...

type
  PixelListener* = proc(path: string; H: seq[StegoHit]) {.nimcall, gcsafe.}
    ## told about every pixel scan that names its file (relay.nim fills it in)

var
  OnPixelScan*: PixelListener = nil

const
  Magic = "ATSG"
  HeaderBytes = 4 + 1 + 1 + 4  ## magic, version, kind, length
  TrailerBytes = 4             ## crc32
  Version = 1'u8
  PreviewChars* = 400
  ScanBytes = 4096             ## how much of each pattern a scan reads
  ReadPatterns* = [spLsbRgb, spLsbRgba, spLsbRed, spLsbGreen, spLsbBlue,
    spLsb2Rgb, spLsbRgbColumns]
    ## what `scanStego` tries without a password

# ---------- the slots of a pattern ----------

proc channelsOf(p: StegoPattern): seq[int] {.role: parser.} =
  ## p: -> which of R(0), G(1), B(2), A(3) hold bits, in order.
  case p
  of spLsbRgba: result = @[0, 1, 2, 3]
  of spLsbRed: result = @[0]
  of spLsbGreen: result = @[1]
  of spLsbBlue: result = @[2]
  else: result = @[0, 1, 2]

proc bitsPerSlot(p: StegoPattern): int {.role: parser.} =
  result = (if p == spLsb2Rgb: 2 else: 1)

proc slotCount*(P: Pixels; p: StegoPattern): int {.role: math.} =
  ## P/p: how many slots the picture offers for the pattern.
  result = max(0, P.w) * max(0, P.h) * channelsOf(p).len
  if P.rgba.len < max(0, P.w) * max(0, P.h) * 4: result = 0

proc capacityBytes*(P: Pixels; p: StegoPattern): int {.role: math.} =
  ## P/p: how many message bytes fit, after the Atlas header and crc.
  ##   640 x 480, spLsbRgb: 921 600 bits -> 115 200 bytes - 14 = 115 186
  result = max(0, P.slotCount(p) * bitsPerSlot(p) div 8 - HeaderBytes - TrailerBytes)

proc fnv64(s: string): uint64 {.role: math.} =
  ## s: a password -> a 64-bit number (FNV-1a). Spreads, does not protect.
  result = 0xcbf29ce484222325'u64
  for c in s:
    result = (result xor uint64(ord(c))) * 0x100000001b3'u64

proc gcd(a, b: int): int {.role: math.} =
  var
    x: int = abs(a)
    y: int = abs(b)
  while y != 0:
    (x, y) = (y, x mod y)
  result = x

proc keyedWalk(n: int; key: string): (int, int) {.role: math.} =
  ## n/key: slot count and password -> (start, step) with step sharing no
  ## divisor with n, so start + i*step (mod n) visits every slot once.
  var
    h: uint64 = fnv64(key)
    step: int = 1
  result = (0, 1)
  if n <= 1: return
  step = int((h shr 20) mod uint64(n - 1)) + 1
  while gcd(step, n) != 1: step = step mod (n - 1) + 1
  result = (int(h mod uint64(n)), step)

proc byteIndex(P: Pixels; p: StegoPattern; slot: int; C: openArray[int]): int
    {.role: math.} =
  ## P/p/slot/C: the byte of `rgba` that slot number `slot` lives in.
  var
    px: int = slot div C.len
    ch: int = C[slot mod C.len]
  if p == spLsbRgbColumns:
    px = (px mod P.h) * P.w + (px div P.h)   # walk down each column first
  result = px * 4 + ch

proc slotOf(P: Pixels; p: StegoPattern; i, n: int; walk: (int, int)): int
    {.inline, role: math.} =
  ## i: the i-th slot used -> its slot number.
  result = (if p == spLsbKeyed: (walk[0] + i * walk[1]) mod n else: i)

# ---------- bits in, bits out ----------

proc readBits(P: Pixels; p: StegoPattern; count: int; msbFirst: bool;
    key: string = ""): seq[byte] {.role: parser, input: user.} =
  ## P/p/count/msbFirst/key: the first `count` bytes the pattern hides
  ## (fewer when the picture is smaller).
  var
    C: seq[int] = channelsOf(p)
    n: int = P.slotCount(p)
    per: int = bitsPerSlot(p)
    walk: (int, int) = keyedWalk(n, key)
    total: int = min(count, n * per div 8)
    bit: int = 0
    slot: int = 0
    v: byte = 0
    b: int = 0
  result = newSeq[byte](max(0, total))
  if total <= 0: return
  while bit < total * 8:
    slot = P.slotOf(p, bit div per, n, walk)
    v = P.rgba[P.byteIndex(p, slot, C)]
    b = int(v shr (per - 1 - bit mod per)) and 1
    if msbFirst: result[bit div 8] = result[bit div 8] or byte(b shl (7 - bit mod 8))
    else: result[bit div 8] = result[bit div 8] or byte(b shl (bit mod 8))
    inc bit

proc writeRaw*(P: var Pixels; p: StegoPattern; A: openArray[byte]; key: string = "")
    {.role: truthBuilder.} =
  ## P/p/A/key: A goes into the slots as it is, high bit of each byte first,
  ## with no container around it (what other tools write; `embed` adds one).
  var
    C: seq[int] = channelsOf(p)
    n: int = P.slotCount(p)
    per: int = bitsPerSlot(p)
    walk: (int, int) = keyedWalk(n, key)
    bit: int = 0
    slot: int = 0
    at: int = 0
    b: byte = 0
    shift: int = 0
  while bit < A.len * 8:
    slot = P.slotOf(p, bit div per, n, walk)
    at = P.byteIndex(p, slot, C)
    b = (A[bit div 8] shr (7 - bit mod 8)) and 1
    shift = per - 1 - bit mod per
    P.rgba[at] = (P.rgba[at] and not byte(1 shl shift)) or byte(int(b) shl shift)
    inc bit

proc crc32*(A: openArray[byte]): uint32 {.role: math.} =
  ## A: bytes -> the CRC-32 of zip and PNG (a check sum, not a secret).
  result = 0xFFFFFFFF'u32
  for x in A:
    result = result xor uint32(x)
    for k in 0 .. 7:
      result = (if (result and 1) != 0: (result shr 1) xor 0xEDB88320'u32 else: result shr 1)
  result = not result

proc safeText(A: openArray[byte]; first, count: int): string {.role: sanitizer.} =
  ## The message as text a label can show: control bytes become "·".
  result = ""
  for i in max(0, first) ..< min(A.len, first + count):
    if A[i] >= 32 or A[i] in {9'u8, 10'u8}: result.add(char(A[i]))
    else: result.add("·")

# ---------- writing ----------

proc atlasFrame*(message: string; kind: StegoKind): seq[byte] {.role: parser.} =
  ## message/kind -> the container bytes of Def. 4 (scAtlas).
  var
    n: int = message.len
    c: uint32 = 0
  result = @[]
  for c in Magic: result.add(byte(c))
  result.add(Version)
  result.add(byte(ord(kind)))
  result.add([byte((n shr 24) and 0xFF), byte((n shr 16) and 0xFF),
    byte((n shr 8) and 0xFF), byte(n and 0xFF)])
  for c in message: result.add(byte(c))
  c = crc32(result)
  result.add([byte(c shr 24), byte((c shr 16) and 0xFF), byte((c shr 8) and 0xFF),
    byte(c and 0xFF)])

proc embed*(P: var Pixels; message: string; pattern: StegoPattern = spLsbRgb;
    kind: StegoKind = mkMessage; key: string = ""): Answer[int] {.role: truthBuilder,
    input: user.} =
  ## P/message/pattern/kind/key: hides the message in P. -> how many bytes
  ## were written, or why not (too long, keyed without a password).
  var F: seq[byte] = @[]
  if pattern == spLsbKeyed and key.len == 0:
    return refuse[int]("the keyed pattern needs a password")
  if message.len > P.capacityBytes(pattern):
    return refuse[int]("the message is " & $message.len & " bytes; this picture holds " &
      $P.capacityBytes(pattern) & " with " & $pattern)
  F = atlasFrame(message, kind)
  P.writeRaw(pattern, F, key)
  result = answer(F.len)

# ---------- reading ----------

proc readAtlas*(P: Pixels; pattern: StegoPattern = spLsbRgb; key: string = ""):
    Answer[StegoHit] {.role: parser, input: user.} =
  ## P/pattern/key: the Atlas container of that pattern, its crc checked.
  var
    H: seq[byte] = P.readBits(pattern, HeaderBytes, true, key)
    n: int = 0
    A: seq[byte] = @[]
    stored, made: uint32 = 0
  if H.len < HeaderBytes or safeText(H, 0, 4) != Magic:
    return refuse[StegoHit]("no Atlas message with " & $pattern)
  n = (int(H[6]) shl 24) or (int(H[7]) shl 16) or (int(H[8]) shl 8) or int(H[9])
  if n < 0 or n > P.capacityBytes(pattern):
    return refuse[StegoHit]("the length " & $n & " is larger than the picture")
  A = P.readBits(pattern, HeaderBytes + n + TrailerBytes, true, key)
  stored = (uint32(A[^4]) shl 24) or (uint32(A[^3]) shl 16) or (uint32(A[^2]) shl 8) or uint32(A[^1])
  made = crc32(A.toOpenArray(0, A.len - TrailerBytes - 1))
  result = answer(StegoHit(pattern: pattern, msbFirst: true, container: scAtlas,
    kind: (if H[5] == 1: mkWatermark else: mkMessage), bytes: n,
    confidence: (if stored == made: 100 else: 60),
    text: safeText(A, HeaderBytes, min(n, PreviewChars)),
    note: (if stored == made: "" else: "crc does not match: damaged or not ours")))

proc startsWith(A: openArray[byte]; s: string): bool {.role: parser.} =
  ## A/s: the bytes of s stand at the start of A.
  result = A.len >= s.len
  for i in 0 ..< min(A.len, s.len):
    if A[i] != byte(s[i]): return false

proc fileKind(A: openArray[byte]): string {.role: parser.} =
  ## A: the first bytes -> a known file kind starting there, or "".
  const
    Kinds: array[7, (string, string)] = [("\x89PNG\r\n", "PNG file"),
      ("PK\x03\x04", "ZIP archive"), ("%PDF-", "PDF document"), ("GIF8", "GIF file"),
      ("\xFF\xD8\xFF", "JPEG file"), ("7z\xbc\xaf", "7-Zip archive"), ("MZ\x90", "Windows program")]
  result = ""
  for k in Kinds:
    if A.startsWith(k[0]): return k[1]

proc readableRun(A: openArray[byte]): int {.role: math.} =
  ## A: bytes -> how many from the start are plain text.
  result = 0
  while result < A.len and (A[result] in {32'u8 .. 126'u8} or A[result] in {9'u8, 10'u8, 13'u8}):
    inc result

proc guess(A: openArray[byte]; p: StegoPattern; msbFirst: bool): StegoHit
    {.role: parser.} =
  ## A: the first ScanBytes of one pattern and bit order -> the best guess
  ## at a container (confidence 0 = nothing).
  var
    colon: int = 0
    n: int = 0
    run: int = readableRun(A)
  result = StegoHit(pattern: p, msbFirst: msbFirst)
  while colon < min(A.len, 10) and A[colon] in {byte('0') .. byte('9')}: inc colon
  if colon > 0 and colon < A.len and A[colon] == byte(':'):
    n = parseInt(safeText(A, 0, colon))
    if n > 0 and readableRun(A.toOpenArray(colon + 1, A.high)) >= min(n, A.len - colon - 1):
      return StegoHit(pattern: p, msbFirst: msbFirst, container: scLength, confidence: 80,
        bytes: n, text: safeText(A, colon + 1, min(n, PreviewChars)))
  if fileKind(A).len > 0:
    return StegoHit(pattern: p, msbFirst: msbFirst, container: scFile, confidence: 70,
      note: fileKind(A), bytes: A.len, text: safeText(A, 0, 32))
  if run >= 16:
    result = StegoHit(pattern: p, msbFirst: msbFirst, container: scText, confidence: 50,
      bytes: run, text: safeText(A, 0, min(run, PreviewChars)))

proc scanStego*(P: Pixels; key: string = ""; path: string = ""): seq[StegoHit]
    {.role: orchestrator, input: user.} =
  ## P/key: every pattern (and, with a password, the keyed one) in both bit
  ## orders. -> what looks like a message, most certain first. Empty = clean.
  ## path: the file the pixels came from; given, the result is also handed
  ## to whoever listens (relay.nim -> Atlas-Titlebar's inspector).
  var
    patterns: seq[StegoPattern] = @ReadPatterns
    a: Answer[StegoHit] = default(Answer[StegoHit])
    g: StegoHit = StegoHit()
    j: int = 0
  result = @[]
  if key.len > 0: patterns.add(spLsbKeyed)
  for p in patterns:
    a = P.readAtlas(p, key)
    if a.ok:
      result.add(a.value)
      continue
    for msb in [true, false]:
      g = guess(P.readBits(p, ScanBytes, msb, key), p, msb)
      if g.confidence > 0: result.add(g)
  for i in 1 ..< result.len:
    j = i
    while j > 0 and result[j].confidence > result[j - 1].confidence:
      swap(result[j], result[j - 1])
      dec j
  {.gcsafe.}:
    if path.len > 0 and not OnPixelScan.isNil: OnPixelScan(path, result)
