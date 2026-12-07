## ------------------------------------------------------------------
## sidestreams <- what rides along with a file besides its picture,
##                its text or its sound
## ------------------------------------------------------------------
##
## A file of a known kind says where it ends. A PNG ends with its IEND
## block, a JPEG with the two bytes FF D9, a GIF with 3B. Programs stop
## reading there, so anything written AFTER that end is never shown - and
## that is where people hide things: a ZIP archive, a program, a script.
## The file still opens as a normal picture.
##
##   cat.png on disk
##   +--------+---------------------------+-------------------------+
##   | 89 PNG | IHDR ... IDAT ... IEND    | PK 03 04 ... (a ZIP)    |
##   +--------+---------------------------+-------------------------+
##   0        8                     formatEnd                      size
##                                         \______ trailing ______/
##
## Def. 1 (side stream): bytes that belong to a file but are not part of
##   its content. Five places are looked at:
##
##   kind          where                                  seen as
##   ────────────  ─────────────────────────────────────  ───────────────────
##   skTrailing    after the end the format names         "after the PNG end"
##   skEmbedded    a program or archive signature inside  "Windows program"
##                 the file (MZ+PE, ELF, ZIP, RAR, 7z,
##                 a script)
##   skMetadata    text blocks of the format (PNG tEXt,   "PNG text: Comment"
##                 zTXt, iTXt, JPEG COM, large APPn)
##   skXattr       extended attributes of the file        "user.xdg.origin.url"
##                 (Linux; e.g. where it was downloaded)
##   skAltStream   NTFS alternate data streams            "Zone.Identifier"
##                 (Windows; e.g. "came from the internet")
##
## Def. 2 (level): how much a finding should worry the reader.
##   slInfo   normal on many files (a comment, the download address)
##   slNotice unusual, worth a look (big text blocks, trailing zeros)
##   slWarn   a program, archive or script where a picture should be
##
## Example:
##
##   var r: Answer[SideReport] = scanSideStreams("/tmp/cat.png", sha256Hex)
##   if r.ok:
##     for f in r.value.findings: echo f.level, " ", f.name, " ", f.length
##     echo r.value.digest          # hand it to VirusTotal later
##
## The hash is a HOOK: Fylgia does not hash (that is Tyr-Crypto's job, see
## agents/BORDERS.md). The caller passes a proc that turns bytes into a hex
## string, or nil for no hash.
##
## Every byte here was written by a stranger. Nothing raises past
## `scanBytes`; every length read from the file is checked against the
## bytes that are really there before it is used.

import std/[os, strutils]
import runePragmas
import ../containers/answer

type
  SideKind* = enum
    skTrailing = "trailing data"
    skEmbedded = "embedded signature"
    skMetadata = "metadata text"
    skXattr = "extended attribute"
    skAltStream = "alternate data stream"

  SideLevel* = enum
    slInfo = "info"
    slNotice = "notice"
    slWarn = "warn"

  SideFinding* {.role: preparedData, expectedCount: [0, 256], lifeCycle: lcJob.} = object
    ## one side stream
    kind*: SideKind
    level*: SideLevel
    name*: string       ## short: "ZIP archive", "PNG text: Comment"
    offset*: int64      ## where it starts in the file; -1 when not in the file
    length*: int64      ## how many bytes
    preview*: string    ## up to PreviewChars printable characters of it

  SideReport* {.role: preparedData, expectedCount: [0, 64], lifeCycle: lcJob.} = object
    ## what was found about one file
    path*: string
    size*: int64          ## bytes on disk
    scanned*: int64       ## bytes read (less than size for a huge file)
    format*: string       ## "PNG", "JPEG", "GIF", "WEBP", "BMP", "PDF" or ""
    formatEnd*: int64     ## where the format says the file ends; -1 = unknown
    findings*: seq[SideFinding]
    digest*: string       ## from the hash hook; "" without one

  HashHook* = proc(A: openArray[byte]): string {.closure, gcsafe.}
    ## bytes -> a hex digest (Tyr-Crypto's SHA-256, for example)

  SideListener* = proc(path: string; R: SideReport) {.nimcall, gcsafe.}
    ## told about every finished scan (relay.nim fills it in; nil = nobody)

var
  OnSideReport*: SideListener = nil
    ## relay.nim sets it once, before any scan; read by every scan after it

const
  MaxScanBytes* = 256 * 1024 * 1024  ## a larger file is read up to here
  MaxFindings* = 64                   ## more are summed up in one finding
  PreviewChars* = 120
  MaxXattrs = 64

# ---------- small readers: every one checks its bounds ----------

proc be32(A: openArray[byte]; i: int): int64 {.role: parser.} =
  ## A/i: four bytes big-endian at i; -1 when they are not all there.
  result = -1
  if i < 0 or i + 4 > A.len: return
  result = (int64(A[i]) shl 24) or (int64(A[i + 1]) shl 16) or
    (int64(A[i + 2]) shl 8) or int64(A[i + 3])

proc le32(A: openArray[byte]; i: int): int64 {.role: parser.} =
  ## A/i: four bytes little-endian at i; -1 when they are not all there.
  result = -1
  if i < 0 or i + 4 > A.len: return
  result = (int64(A[i + 3]) shl 24) or (int64(A[i + 2]) shl 16) or
    (int64(A[i + 1]) shl 8) or int64(A[i])

proc be16(A: openArray[byte]; i: int): int {.role: parser.} =
  result = -1
  if i < 0 or i + 2 > A.len: return
  result = (int(A[i]) shl 8) or int(A[i + 1])

proc le16(A: openArray[byte]; i: int): int {.role: parser.} =
  result = -1
  if i < 0 or i + 2 > A.len: return
  result = (int(A[i + 1]) shl 8) or int(A[i])

proc startsAt(A: openArray[byte]; i: int; s: string): bool {.role: parser.} =
  ## A/i/s: the bytes of s stand at i.
  result = i >= 0 and i + s.len <= A.len
  if not result: return
  for k in 0 ..< s.len:
    if A[i + k] != byte(s[k]): return false

proc printable*(A: openArray[byte]; first, count: int): string {.role: sanitizer,
    input: user.} =
  ## A/first/count: up to `count` bytes from `first` as safe text: letters,
  ## digits, punctuation and spaces stay; anything else becomes "·".
  result = ""
  for i in max(0, first) ..< min(A.len, first + max(0, count)):
    if A[i] in {32'u8 .. 126'u8}: result.add(char(A[i]))
    elif A[i] in {9'u8, 10'u8, 13'u8}: result.add(' ')
    else: result.add("·")

# ---------- where each format ends ----------

proc pngEnd(A: openArray[byte]; F: var seq[SideFinding]): int64 {.role: parser.} =
  ## A: a PNG. Walks its blocks; notes text blocks; -> the byte after IEND.
  ##   block = length(4, BE) type(4) data(length) crc(4)
  var
    i: int = 8
    n: int64 = 0
    kind: string = ""
    key: int = 0
  result = -1
  while i + 12 <= A.len:
    n = be32(A, i)
    if n < 0 or n > int64(A.len - i - 12): return
    kind = printable(A, i + 4, 4)
    if kind in ["tEXt", "zTXt", "iTXt"]:
      key = i + 8
      while key < i + 8 + int(n) and A[key] != 0: inc key
      F.add(SideFinding(kind: skMetadata, level: (if n > 4096: slNotice else: slInfo),
        name: "PNG " & kind & ": " & printable(A, i + 8, min(key - i - 8, 40)),
        offset: int64(i), length: n + 12,
        preview: printable(A, key + 1, min(PreviewChars, i + 8 + int(n) - key - 1))))
    i = i + 12 + int(n)
    if kind == "IEND": return int64(i)

proc jpegEnd(A: openArray[byte]; F: var seq[SideFinding]): int64 {.role: parser.} =
  ## A: a JPEG. Walks its segments, then the picture data after each start
  ## of scan (FF00 and FFD0..D7 are inside it); -> the byte after FF D9.
  var
    i: int = 2
    m: int = 0
    n: int = 0
  result = -1
  while i + 4 <= A.len:
    if A[i] != 0xFF: return
    m = int(A[i + 1])
    if m == 0xD9: return int64(i + 2)
    if m == 0xFF:
      inc i
      continue
    if m in 0xD0 .. 0xD7 or m == 0x01:
      i = i + 2
      continue
    n = be16(A, i + 2)
    if n < 2 or i + 2 + n > A.len: return
    if m == 0xFE:
      F.add(SideFinding(kind: skMetadata, level: (if n > 4096: slNotice else: slInfo),
        name: "JPEG comment", offset: int64(i), length: int64(n + 2),
        preview: printable(A, i + 4, min(PreviewChars, n - 2))))
    elif m in 0xE2 .. 0xEF and n > 16384:
      F.add(SideFinding(kind: skMetadata, level: slNotice,
        name: "JPEG APP" & $(m - 0xE0) & " block", offset: int64(i), length: int64(n + 2),
        preview: printable(A, i + 4, min(40, n - 2))))
    i = i + 2 + n
    if m == 0xDA:
      while i + 1 < A.len and not (A[i] == 0xFF and A[i + 1] != 0 and
          A[i + 1] notin 0xD0'u8 .. 0xD7'u8):
        inc i

proc gifSubBlocks(A: openArray[byte]; i: int): int {.role: parser.} =
  ## A/i: a chain of sub-blocks (length, bytes ... 0). -> the byte after it, -1 broken.
  result = i
  while result < A.len and A[result] != 0:
    result = result + 1 + int(A[result])
  if result >= A.len: return -1
  inc result

proc gifEnd(A: openArray[byte]): int64 {.role: parser.} =
  ## A: a GIF. Walks screen, colour table, extensions and frames; -> after 3B.
  var
    i: int = 13
    flags: int = 0
  result = -1
  if A.len < 13: return
  if (A[10] and 0x80) != 0: i = i + 3 * (1 shl (int(A[10] and 7) + 1))
  while i < A.len:
    case A[i]
    of 0x3B: return int64(i + 1)
    of 0x21:
      if i + 2 > A.len: return
      i = gifSubBlocks(A, i + 2)
    of 0x2C:
      if i + 10 > A.len: return
      flags = int(A[i + 9])
      i = i + 10
      if (flags and 0x80) != 0: i = i + 3 * (1 shl ((flags and 7) + 1))
      i = gifSubBlocks(A, i + 1)
    else: return
    if i < 0: return

proc pdfEnd(A: openArray[byte]): int64 {.role: parser.} =
  ## A: a PDF. -> the end of its LAST "%%EOF" line (later updates may append).
  var i: int = A.len - 5
  result = -1
  while i >= 0:
    if startsAt(A, i, "%%EOF"):
      result = int64(i + 5)
      while result < A.len and A[result] in {10'u8, 13'u8}: inc result
      return
    dec i

proc formatOf*(A: openArray[byte]): string {.role: parser.} =
  ## A: the first bytes of a file -> "PNG", "JPEG", ... or "".
  result = ""
  if startsAt(A, 0, "\x89PNG\r\n\x1a\n"): result = "PNG"
  elif A.len >= 3 and A[0] == 0xFF and A[1] == 0xD8 and A[2] == 0xFF: result = "JPEG"
  elif startsAt(A, 0, "GIF87a") or startsAt(A, 0, "GIF89a"): result = "GIF"
  elif startsAt(A, 0, "RIFF") and startsAt(A, 8, "WEBP"): result = "WEBP"
  elif startsAt(A, 0, "BM"): result = "BMP"
  elif startsAt(A, 0, "%PDF-"): result = "PDF"

proc formatEndOf(A: openArray[byte]; format: string; F: var seq[SideFinding]): int64
    {.role: parser.} =
  ## A/format: -> where the format says the file ends; -1 when it does not say.
  case format
  of "PNG": result = pngEnd(A, F)
  of "JPEG": result = jpegEnd(A, F)
  of "GIF": result = gifEnd(A)
  of "WEBP": result = (if le32(A, 4) >= 0: le32(A, 4) + 8 + (le32(A, 4) and 1) else: -1)
  of "BMP": result = le32(A, 2)
  of "PDF": result = pdfEnd(A)
  else: result = -1
  if result > int64(A.len) or result < -1: result = -1

# ---------- signatures of things that do not belong in a picture ----------

proc signatureAt*(A: openArray[byte]; i: int; loose: bool = false): string {.role: parser.} =
  ## A/i: the name of a program, archive or script that starts at i, or "".
  ## Short signatures (MZ) are confirmed by their header before they count.
  ## loose: also the weak ones (gzip, 3 bytes) that turn up by chance inside
  ## large compressed pictures - only asked for where something is ALREADY
  ## known not to belong (right after the end of the file).
  var pe: int64 = 0
  result = ""
  if i < 0 or i >= A.len: return
  case char(A[i])
  of 'M':
    if startsAt(A, i, "MZ"):
      pe = le32(A, i + 0x3C)
      if pe > 0 and pe < 4096 and startsAt(A, i + int(pe), "PE\0\0"): result = "Windows program"
  of '\x7f':
    if startsAt(A, i, "\x7fELF") and i + 5 < A.len and A[i + 4] in {1'u8, 2'u8}:
      result = "Linux program"
  of 'P':
    if startsAt(A, i, "PK\x03\x04"): result = "ZIP archive"
  of 'R':
    if startsAt(A, i, "Rar!\x1a\x07"): result = "RAR archive"
  of '7':
    if startsAt(A, i, "7z\xbc\xaf\x27\x1c"): result = "7-Zip archive"
  of '\x1f':
    if loose and startsAt(A, i, "\x1f\x8b\x08"): result = "gzip data"
  of '%':
    if startsAt(A, i, "%PDF-"): result = "PDF document"
  of '#':
    if startsAt(A, i, "#!/bin/") or startsAt(A, i, "#!/usr/"): result = "script"
  of '<':
    for s in ["<script", "<SCRIPT", "<?php", "<html", "<HTML", "<svg"]:
      if startsAt(A, i, s): result = "markup / script (" & s & ")"
  else: discard

proc addFinding(F: var seq[SideFinding]; f: SideFinding) {.role: truthBuilder.} =
  ## F/f: f is kept while there is room; the last slot sums up the rest.
  if F.len < MaxFindings - 1:
    F.add(f)
  elif F.len == MaxFindings - 1:
    F.add(SideFinding(kind: f.kind, level: slNotice, name: "more findings (not listed)",
      offset: -1, length: 0))

proc scanEmbedded(A: openArray[byte]; first, last: int; F: var seq[SideFinding])
    {.role: parser.} =
  ## A/first/last: looks for signatures between first and last (the content
  ## of the file, past its own header).
  var
    i: int = max(1, first)
    s: string = ""
  while i < min(last, A.len):
    s = signatureAt(A, i)
    if s.len > 0:
      F.addFinding(SideFinding(kind: skEmbedded, level: slWarn, name: s,
        offset: int64(i), length: int64(min(A.len, last) - i), preview: printable(A, i, 40)))
      i = i + 4
    else:
      inc i

proc describeTrailing(A: openArray[byte]; at: int): SideFinding {.role: parser.} =
  ## A/at: the bytes after the format's end -> what they are.
  var
    s: string = signatureAt(A, at, loose = true)
    zeros: bool = true
  for i in at ..< A.len:
    if A[i] != 0:
      zeros = false
      break
  result = SideFinding(kind: skTrailing, offset: int64(at), length: int64(A.len - at),
    preview: printable(A, at, PreviewChars))
  if s.len > 0:
    result.level = slWarn
    result.name = s & " after the end"
  elif zeros:
    result.level = slInfo
    result.name = "zero padding after the end"
  else:
    result.level = slNotice
    result.name = $(A.len - at) & " unknown bytes after the end"

proc scanBytes*(A: openArray[byte]): SideReport {.role: parser, input: user.} =
  ## A: the bytes of a file (or its first MaxScanBytes). Format, its end,
  ## trailing data, embedded signatures and text blocks. Never raises.
  var
    F: seq[SideFinding] = @[]
    stop: int = A.len
  result = SideReport(size: int64(A.len), scanned: int64(A.len), formatEnd: -1)
  try:
    result.format = formatOf(A)
    result.formatEnd = formatEndOf(A, result.format, F)
    if result.formatEnd > 0: stop = int(result.formatEnd)
    if result.format.len > 0: scanEmbedded(A, 1, stop, F)
    if result.formatEnd > 0 and result.formatEnd < int64(A.len):
      F.addFinding(describeTrailing(A, int(result.formatEnd)))
  except CatchableError, RangeDefect, IndexDefect:
    F.addFinding(SideFinding(kind: skTrailing, level: slNotice,
      name: "the file could not be read to its end", offset: -1))
  result.findings = F

# ---------- what the file system keeps beside the bytes ----------

when defined(linux):
  proc c_listxattr(path: cstring; list: cstring; size: csize_t): int
    {.importc: "listxattr", header: "<sys/xattr.h>".}
  proc c_getxattr(path, name: cstring; value: pointer; size: csize_t): int
    {.importc: "getxattr", header: "<sys/xattr.h>".}

  proc readXattrs*(path: string): seq[SideFinding] {.role: dataFetcher.} =
    ## path: a file -> its extended attributes (name, size, the value as text).
    var
      names: string = ""
      n: int = 0
      v: string = ""
      got: int = 0
    result = @[]
    n = c_listxattr(path.cstring, nil, 0)
    if n <= 0 or n > 65536: return
    names = newString(n)
    n = c_listxattr(path.cstring, names.cstring, csize_t(n))
    if n <= 0: return
    for name in names[0 ..< n].split('\0'):
      if name.len == 0 or result.len >= MaxXattrs: continue
      got = c_getxattr(path.cstring, name.cstring, nil, 0)
      v = ""
      if got in 1 .. 65536:
        v = newString(got)
        got = c_getxattr(path.cstring, name.cstring, addr v[0], csize_t(got))
      result.add(SideFinding(kind: skXattr,
        level: (if name.startsWith("user.") and got > 4096: slNotice else: slInfo),
        name: name, offset: -1, length: int64(max(0, got)),
        preview: printable(toOpenArrayByte(v, 0, v.high), 0, PreviewChars)))
elif defined(windows):
  type
    StreamData {.bycopy.} = object
      size: int64
      name: array[296, uint16]
  proc FindFirstStreamW(path: WideCString; level: cint; data: ptr StreamData;
    flags: uint32): pointer {.importc, stdcall, dynlib: "kernel32".}
  proc FindNextStreamW(h: pointer; data: ptr StreamData): cint
    {.importc, stdcall, dynlib: "kernel32".}
  proc FindClose(h: pointer): cint {.importc, stdcall, dynlib: "kernel32".}

  proc streamName(d: StreamData): string {.role: parser.} =
    result = ""
    for c in d.name:
      if c == 0: break
      result.add(if c < 128: char(c) else: '?')

  proc readXattrs*(path: string): seq[SideFinding] {.role: dataFetcher.} =
    ## path: a file -> its NTFS alternate data streams (all but the main one).
    ## "Zone.Identifier" means the file came from the internet.
    var
      d: StreamData = StreamData()
      h: pointer = nil
      name: string = ""
    result = @[]
    h = FindFirstStreamW(newWideCString(path), 0, addr d, 0)
    if h.isNil or cast[int](h) == -1: return
    while true:
      name = streamName(d)
      if name != "::$DATA" and result.len < MaxXattrs:
        result.add(SideFinding(kind: skAltStream,
          level: (if "Zone.Identifier" in name: slInfo else: slNotice),
          name: name, offset: -1, length: d.size))
      if FindNextStreamW(h, addr d) == 0: break
    discard FindClose(h)
else:
  proc readXattrs*(path: string): seq[SideFinding] {.role: dataFetcher.} =
    result = @[]

# ---------- the one call ----------

proc scanSideStreams*(path: string; hash: HashHook = nil;
    maxBytes: int = MaxScanBytes): Answer[SideReport] {.role: orchestrator, input: user.} =
  ## path: a file; hash: bytes -> hex, or nil; maxBytes: read at most this.
  ## -> everything found, or why the file could not be read.
  var
    f: File = nil
    A: seq[byte] = @[]
    size: int64 = 0
    r: SideReport = SideReport()
  try:
    size = getFileSize(path)
    if not open(f, path, fmRead): return refuse[SideReport]("cannot open " & path)
    A = newSeq[byte](int(min(size, int64(max(0, maxBytes)))))
    if A.len > 0 and readBytes(f, A, 0, A.len) != A.len:
      return refuse[SideReport]("short read: " & path)
  except CatchableError as e:
    return refuse[SideReport](e.msg)
  finally:
    if not f.isNil: close(f)
  r = scanBytes(A)
  r.path = path
  r.size = size
  for x in readXattrs(path): r.findings.addFinding(x)
  if not hash.isNil:
    try: r.digest = hash(A)
    except CatchableError: r.digest = ""
  {.gcsafe.}:
    if not OnSideReport.isNil: OnSideReport(path, r)
  result = answer(r)

proc worst*(R: SideReport): SideLevel {.role: parser.} =
  ## R: a report -> its most worrying level (slInfo when there is nothing).
  result = slInfo
  for f in R.findings:
    if f.level > result: result = f.level
