## Side streams and hidden messages (src/protocols/hidden): what is found in
## a clean file, a file with something appended, garbage, and pictures with
## messages written by us and by other tools' patterns.
import std/[unittest, strutils]
import runePragmas
import ../../src/protocols/containers/answer
import ../../src/protocols/hidden/[sidestreams, stego, relay]

proc bytesOf(s: string): seq[byte] {.role: helper.} =
  for c in s: result.add(byte(c))

proc tinyPng(): seq[byte] {.role: helper.} =
  ## signature, one tEXt block (Comment=hi), IEND. CRCs are not checked.
  result = bytesOf("\x89PNG\r\n\x1a\n")
  result.add(bytesOf("\x00\x00\x00\x0AtEXtComment\x00hi\x00\x00\x00\x00"))
  result.add(bytesOf("\x00\x00\x00\x00IEND\xaeB`\x82"))

proc noise(w, h: int): Pixels {.role: helper.} =
  ## a picture of made-up colours (a fixed sequence, the same every run)
  var x: uint32 = 2463534242'u32
  result = Pixels(w: w, h: h, rgba: newSeq[byte](w * h * 4))
  for i in 0 ..< result.rgba.len:
    x = x xor (x shl 13)
    x = x xor (x shr 17)
    x = x xor (x shl 5)
    result.rgba[i] = byte(x and 0xFF)

suite "side streams":
  # {.testKind: tkUnit, covers: "scanBytes".}
  test "a clean PNG ends at IEND and only its text block is noted":
    var R: SideReport = scanBytes(tinyPng())
    check R.format == "PNG"
    check R.formatEnd == int64(tinyPng().len)
    check R.findings.len == 1 and R.findings[0].kind == skMetadata
    check "Comment" in R.findings[0].name and R.worst() == slInfo

  # {.testKind: tkUnit, covers: "scanBytes".}
  test "a ZIP appended after IEND is a warning, with its place":
    var
      A: seq[byte] = tinyPng()
      at: int = A.len
      R: SideReport = default(SideReport)
    A.add(bytesOf("PK\x03\x04secret.txt...."))
    R = scanBytes(A)
    check R.worst() == slWarn
    check R.findings[^1].kind == skTrailing and R.findings[^1].offset == int64(at)
    check "ZIP" in R.findings[^1].name

  # {.testKind: tkUnit, covers: "scanBytes".}
  test "a Windows program inside a GIF is found; JPEG end and trailing bytes too":
    var
      G: seq[byte] = bytesOf("GIF89a\x01\x00\x01\x00\x00\x00\x00")
      J: seq[byte] = bytesOf("\xFF\xD8\xFF\xFE\x00\x05hey\xFF\xDA\x00\x02\x11\x22\xFF\x00\x33\xFF\xD9")
      M: seq[byte] = bytesOf("MZ")
    M.setLen(0x40)
    M[0x3C] = 0x40
    M.add(bytesOf("PE\x00\x00"))
    G.add(bytesOf("\x21\xFE"))
    G.add(byte(M.len))
    G.add(M)
    G.add(bytesOf("\x00\x3B"))
    check scanBytes(G).findings.len == 1 and scanBytes(G).findings[0].name == "Windows program"
    check scanBytes(G).formatEnd == int64(G.len)
    J.add(bytesOf("tail"))
    check scanBytes(J).formatEnd == int64(J.len - 4)
    check scanBytes(J).findings[^1].kind == skTrailing

  # {.testKind: tkFuzz, covers: "scanBytes".}
  test "garbage, cut files and lying lengths never raise":
    var A: seq[byte] = tinyPng()
    A[11] = 0xFF                   # the text block claims 4 GB
    check scanBytes(A).formatEnd == -1
    check scanBytes(@[]).format == ""
    check scanBytes(bytesOf("\xFF\xD8\xFF\xE1\xFF\xFF")).formatEnd == -1
    check scanBytes(bytesOf("GIF89a\x01\x00\x01\x00\xFF\x00\x00")).formatEnd == -1
    for n in 0 ..< tinyPng().len: discard scanBytes(tinyPng()[0 ..< n])

  # {.testKind: tkSmoke, covers: "scanSideStreams".}
  test "a file on disk is read, hashed by the hook, and a missing one refused":
    var
      path: string = "build/test_hidden.png"
      r: Answer[SideReport] = default(Answer[SideReport])
    writeFile(path, cast[string](tinyPng()))
    r = scanSideStreams(path, proc(A: openArray[byte]): string = "len" & $A.len)
    check r.ok and r.value.digest == "len" & $tinyPng().len
    check not scanSideStreams("build/no-such-file.png").ok

suite "hidden messages":
  # {.testKind: tkUnit, covers: "embed, readAtlas".}
  test "every pattern carries a message there and back, crc checked":
    var P: Pixels = default(Pixels)
    for p in StegoPattern:
      P = noise(40, 30)
      check P.embed("hello there", p, key = "pw").ok
      check P.readAtlas(p, "pw").value.text == "hello there"
      check P.readAtlas(p, "pw").value.confidence == 100

  # {.testKind: tkUnit, covers: "scanStego".}
  test "a scan finds our message and a watermark; a clean picture has none":
    var P: Pixels = noise(64, 64)
    check scanStego(P).len == 0
    discard P.embed("(c) Sirius 2026", spLsbBlue, mkWatermark)
    check scanStego(P)[0].pattern == spLsbBlue
    check scanStego(P)[0].kind == mkWatermark

  # {.testKind: tkUnit, covers: "scanStego".}
  test "other tools' shapes: a length prefix, plain text, a file":
    var
      P: Pixels = noise(64, 64)
      Q: Pixels = noise(64, 64)
    P.writeRaw(spLsbRgb, bytesOf("11:hello world and more"))
    check scanStego(P)[0].container == scLength and scanStego(P)[0].text == "hello world"
    Q.writeRaw(spLsbRed, bytesOf("\x89PNG\r\n\x1a\n...."))
    check scanStego(Q)[0].container == scFile

  # {.testKind: tkEdgeCase, covers: "embed".}
  test "too long, a keyed pattern without password, and a tiny picture are refused":
    var P: Pixels = noise(4, 4)
    check not P.embed(repeat('x', 100), spLsbRgb).ok
    check not P.embed("hi", spLsbKeyed).ok
    check P.capacityBytes(spLsbRgb) == 0
    check not Pixels(w: 10, h: 10, rgba: @[]).readAtlas(spLsbRgb).ok

  # {.testKind: tkEdgeCase, covers: "readAtlas".}
  test "the wrong password reads nothing; a flipped bit fails the crc":
    var P: Pixels = noise(40, 40)
    discard P.embed("secret", spLsbKeyed, key = "right")
    check not P.readAtlas(spLsbKeyed, "wrong").ok
    P = noise(40, 40)
    discard P.embed("secret", spLsbRgb)
    P.rgba[4 * 30] = P.rgba[4 * 30] xor 1
    check P.readAtlas(spLsbRgb).value.confidence < 100

suite "relay":
  # {.testKind: tkIntegration, covers: "noteSide, notePixels, relayEntries".}
  test "a scan that names its file lands in the relay, once per file":
    var
      path: string = "build/test_relay.png"
      before: int = relayVersion()
      P: Pixels = noise(32, 32)
      E: seq[RelayEntry] = @[]
    relayClear()
    writeFile(path, cast[string](tinyPng()))
    discard scanSideStreams(path)
    discard P.embed("hi", spLsbRgb)
    discard scanStego(P, path = path)
    discard scanStego(P)                       # no path: not relayed
    E = relayEntries()
    check relayVersion() > before
    check E.len == 1 and E[0].path == path
    check E[0].sideScanned and E[0].side.format == "PNG"
    check E[0].hits.len == 1 and E[0].hits[0].text == "hi"
