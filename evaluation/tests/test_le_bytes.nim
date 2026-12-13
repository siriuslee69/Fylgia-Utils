## ---------------------------------------------------------------------
## LE Bytes and CLI Words Tests <- numbers, fields and command tables
## ---------------------------------------------------------------------

import std/[os, unittest]

import ../../src/protocols/io/le_bytes
import ../../src/protocols/io/cli_words
import runePragmas

type
  Word = Command[proc(n: int): int {.nimcall.}]

proc twice(n: int): int {.nimcall, role: math.} =
  ## n: doubled.
  result = n * 2

const
  words: array[2, Word] = [Word(name: "twice", run: twice),
    Word(name: "pair", needs: 2, run: twice)]

suite "le bytes":
  # {.testKind: tkProperty, covers: "appendU16Le|appendU32Le|appendU64Le|readU16Le|readU32Le|readU64Le|addLE|takeLE".}
  test "a number reads back, and both ways write the same bytes":
    var
      A: seq[byte] = @[]
      B: seq[byte] = @[]
      o: int = 0
    A.appendU16Le(0x1122'u16)
    A.appendU32Le(0x33445566'u32)
    A.appendU64Le(0x778899AABBCCDDEE'u64)
    B.addLE(0x1122'u64, 2)
    B.addLE(0x33445566'u64, 4)
    B.addLE(0x778899AABBCCDDEE'u64, 8)
    check A == B
    check A[0] == 0x22'u8 and A[2] == 0x66'u8
    check readU16Le(A, 0) == 0x1122'u16
    check readU32Le(A, 2) == 0x33445566'u32
    check readU64Le(A, 6) == 0x778899AABBCCDDEE'u64
    check takeLE(A, o, 2) == 0x1122'u64 and o == 2

  # {.testKind: tkUnit, covers: "addSized|takeSized|takeText|stringToBytes|bytesToString|hexOf|unhex".}
  test "a field is its length, then itself":
    var
      A: seq[byte] = @[]
      o: int = 0
    A.addSized("hi", 2)
    check hexOf(A) == "02006869"
    check unhex("02006869") == A
    check takeText(A, o, 2) == "hi" and o == 4
    check bytesToString(stringToBytes("a\0b")) == "a\0b"
    expect ValueError:
      A.addSized(newSeq[byte](256), 1)

  # {.testKind: tkEdgeCase, covers: "takeLE|takeBytes|takeSized|unhex".}
  test "what reaches past the end raises, and the place does not move":
    var
      o: int = 0
    expect ValueError:
      discard takeLE([1'u8], o, 2)
    expect ValueError:
      discard takeBytes([1'u8], o, -1)
    check o == 0
    expect ValueError:
      discard takeSized([255'u8, 255, 255, 255, 255, 255, 255, 255, 1], o, 8)
    expect ValueError:
      discard unhex("0")
    expect ValueError:
      discard unhex("_1")

  # {.testKind: tkEdgeCase, covers: "takeCount".}
  test "a count larger than what is left is refused":
    var
      o: int = 0
    check takeCount([2'u8, 0, 9, 9], o, 2, 1) == 2 and o == 2
    o = 0
    expect ValueError:
      discard takeCount([2'u8, 0, 9, 9], o, 2, 2)
    o = 0
    expect ValueError:
      discard takeCount([255'u8, 255, 255, 255, 255, 255, 255, 255, 1], o, 8, 1)

suite "cli words":
  # {.testKind: tkUnit, covers: "commandAt".}
  test "a word is found by name":
    check words.commandAt("pair") == 1 and words[1].needs == 2
    check words[words.commandAt("twice")].run(4) == 8
    check words.commandAt("thrice") == -1

  # {.testKind: tkUnit, covers: "secretFrom|typedOrAsked".}
  test "a secret's file wins over the typed one, and a missing file is said":
    var
      path: string = getTempDir() / "fylgia_secret_" & $getCurrentProcessId()
    writeFile(path, "from the file\n")
    check secretFrom(path, "typed") == "from the file"
    removeFile(path)
    expect IOError:
      discard secretFrom(path, "typed")
    check secretFrom("", "typed") == "typed"
    check typedOrAsked("typed", "never asked") == "typed"
