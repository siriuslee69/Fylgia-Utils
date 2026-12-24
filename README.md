# Fylgia Utils

## Installation

A library: nothing runs by itself. NixOS and Windows 11 are the same. Checked with Nim 2.4.

```sh
git submodule add https://github.com/siriuslee69/fylgia-utils submodules/Fylgia-Utils
git submodule add https://github.com/siriuslee69/Rune-Pragmas submodules/Rune-Pragmas
```

```nim
# config.nims of your program
switch("path", thisDir() & "/submodules/Fylgia-Utils/src")
switch("path", thisDir() & "/submodules/Rune-Pragmas/meta")

# your program: import only the module you use
import protocols/containers/answer
```

To work on Fylgia itself: clone it and run `nimble test`.

## What is in it

This repo is meant to be a collection of some code I often use and want to have access to.

It also contains reusable parsers and small query helpers that are intended to
be shared across other repos instead of being reimplemented locally. The first
one is the boolean text-query parser under `src/protocols/text_query/`,
which accepts queries such as:

```text
invoice AND 2025 AND NOT draft
("project alpha" AND notes) OR archive
```

The matcher is substring-based by default and is meant for lightweight path,
tag, and search filtering.

`src/protocols/containers/circ_seq.nim` provides `CircSeq`, a growable circular
FIFO sequence for inboxes and queues. It supports `push`, `pop`, runtime
capacity changes, and normal `queue[0]` array notation for logical reads
without shifting stored values on every pop.

`src/protocols/containers/answer.nim` says whether a routine worked. It stays inside
the program (no byte layout).

```text
  type        fields             for a routine that
  ----------  -----------------  --------------------------------
  Answer[T]   ok, value, err     hands something back
  Outcome     ok, err            only works, or does not

  word                      what it does
  ------------------------  ---------------------------------------------------
  answer(v), succeeded()    it worked
  return failed("why")      it did not (any result with ok and err)
  x = f().orReturn          the value; or this routine ends here, failed for
  f().orReturn("head: ")      f's reason ("head: " in front of it)
  x = f().orRaise(IOError)  the value; or the reason as an exception
```

```nim
proc loadShard(path: string): Answer[Shard] =
  var
    A: seq[byte] = @[]
  A = readFileBytes(path).orReturn
  checkSize(A).orReturn("the shard: ")
  if A[0] != 7:
    return failed("not a shard")
  result = answer(Shard(body: A))
```

`failed` and `orReturn` hand back a fresh result: what was in `result` is dropped. A
failure never reads ok, even with an empty reason. Otter's `fix exits` turns the
hand-written form into these words.

`src/protocols/time/time_utils.nim` provides `nowParts()`: the local clock as
`(hour, minute, wday, month, day)`, with `wday` 0 = Sunday. `partsOf(t)` gives the
same five numbers for any fixed time. Example: `examples/now_parts.nim`.

## ⟢ Auto threader 🧵

`src/protocols/threads/auto_thread.nim` spreads independent work over
every core. There are three ways in:

```nim
import fylgia_utils/protocols/threads/auto_thread   # or the umbrella module

proc lineCount(p: string): int = readFile(p).countLines()

var
  n: seq[int] = parallelMap(@["a.nim", "b.nim", "c.nim"], lineCount)
    # one call per item, answers in the items' order

proc biggerLater(A: seq[int], i: int): int = ...      # row i against i+1 ..
var
  m: seq[int] = parallelRange(A.len, A, biggerLater)
    # one call per number 0 ..< n, every call handed the same A

together:                                             # each line at once
  report.shape = shapeReport(src, dir)
  report.secrets = secretsOf(dir, files)
```

Def. 1: the *budget* is how many threads may work at once. Every call shares it, so
nested calls cannot multiply.

Def. 2: the *crew* (`crew.nim`) is the set of helper threads. They are started at the
first use and then sleep between calls. The calling thread always works too:

```
caller        hangs up a board of numbered jobs, takes numbers itself ... goes on
helper 1      wakes, takes numbers ................................. sleeps again
helper 2      wakes, takes numbers ................................. sleeps again
```

A call costs about 33 microseconds before any work is done (290 when each call started
its own threads; 64 jobs, 32 cores, 2026-12-24).

```
setting              effect
───────────────────  ───────────────────────────────────────────
(nothing)            one thread per processor core
FYLGIA_THREADS=4     at most 4 at once (read once, at first use)
setThreadLimit(1)    everything one after another, from code
-d:fylgiaNoThreads   no thread is ever started (small boards)
--threads:off        the same, picked automatically
```

⚠ The routine handed in must only *read* what it is given and write only
its own answer. Reading one `seq` from many threads is fine; writing one
shared variable, or sharing a `ref`, is not. A job that raises does not
stop the others; the first failure comes back on the calling thread as a
`ThreadJobError` that names the job (`job 2: ...`, or the line's own text
inside `together`).

⚠ Never start an outside program with `execCmdEx` from inside a job:
`std/osproc` makes its pipes without close-on-exec, and 400 `git` calls
spread over 32 threads fail with `Bad file descriptor` or hang for good.
`execCmdShared(command)` gives the same answer and lets one program
through at a time; the work around it stays parallel.


## ⟢ Errands: the thread that must not wait 🐦

Def. 3: an *errand* (`threads/errand.nim`) is ONE long job on another thread, with its
own copy of what it needs (the *bag*). `parallelMap` waits until all is done; an errand
lets the caller go on.

```nim
import protocols/threads/errand

proc load(path: var string): int = readFile(path).len

var e = startErrand("big.bin", load)   # comes back at once
while not e.isOver:                    # never waits
  drawWindow()
var got = e.finish()                   # Answer[int]; an error stands in got.err
```

In a program built on `asyncdispatch` (one thread that serves everybody in turn), use
`threads/errand_async.nim`; the others are served while the job runs:

```nim
var got = await awayFromLoop("big.bin", load)
```

```
I have ...                                          I use
--------------------------------------------------  ----------------------------
many small jobs, and I wait for all of them         parallelMap, parallelRange
two or three different calls, and I wait            together:
one long job, and this thread must go on            startErrand
one long job, inside an async program               await awayFromLoop
```

⚠ Nothing in the bag may be a `ref` that the caller still uses. An errand that is dropped
is waited for; at most 64 run at once, the rest stand in line. Example: `examples/errands.nim`.

## ⟢ Intake: what a stranger sent, after it was checked 🚪

Four repos read bytes that strangers wrote (Bifrost, Nebel, Fjord, Torii). 55 of the 108
attack rows in Nebel's `docs/attack_catalog.md` came down to three habits, so the habit is
fixed once, here, in four small types. Each can only be made by one checking routine; the
compiler refuses to build one by hand (`evaluation/tests/test_intake.nim`, "refused").

```text
  type       made by                    what it says                              example use
  ---------  -------------------------  ----------------------------------------  -----------------------------
  Bounded    bounded(x, limit)          this outside number is inside its NAMED   newSeq, a loop, a timer
                                        limit
  Who        whoOfAddress / whoOfKey    one name for one sender, however written  every table of limits or trust
  Admitted   admit(who, proof, nowMs)   this sender passed a proof, which one      any routine that changes a table
  address    (module)                   one reading of an IPv4/IPv6 address        Who, restriction lists
```

```nim
import fylgia_utils                          # or: import protocols/intake/bounded

const entryLimit = limit("entries", 1000)
var c = bounded(count, entryLimit)             # count: a number out of someone's bytes
if not c.ok: return refuse(c.err)              # "entries 65535 is outside 0 .. 1000"
var E = boundedSeq[int](c.value)               # only a Bounded may size memory
for i in c.value: E[i] = readEntry(A, i)
```

Run `nim c -r examples/intake_decoder.nim`. Otter's `door-check` (OUTSIDE NUMBER, OPEN DOOR,
RE-READ, SECRET BRANCH, NO DEADLINE) reads the source of any repo for the places that skip them;
the rules, the eight classes and the reasons are in `Nebel-DecentralizedDB/docs/attack_classes.md`.

Moved here from Bifrost on 2026-11-19: `protocols/intake/address.nim` (the IPv4/IPv6 reader and
`hostGroupKey`: an IPv6 /64 is ONE sender, `::ffff:a.b.c.d` is `a.b.c.d`).

## ⟢ Hidden data: side streams and messages in pictures 🔍

Every program that opens files a stranger made (a picture from the web, an attachment)
can ask two questions with the same calls. Both live in `src/protocols/hidden/`.

**Def. H1 (side stream).** Bytes that belong to a file but are not part of what it shows.
A PNG ends with its IEND block; programs stop reading there, so bytes AFTER it are never
seen. That is where people hide an archive or a program; the picture still opens.

```text
  cat.png
  +--------+-------------------------+----------------------+
  | 89 PNG | IHDR ... IDAT ... IEND  | PK 03 04 ... a ZIP   |  <- skTrailing, slWarn
  +--------+-------------------------+----------------------+
  0                          formatEnd                    size
```

```text
  kind          what is looked at                                  level when found
  ────────────  ─────────────────────────────────────────────────  ─────────────────────────
  skTrailing    bytes after the end the format names (PNG, JPEG,   warn: a program/archive
                GIF, WebP, BMP, PDF)                                notice: unknown bytes
  skEmbedded    a program, archive or script signature inside       warn
                the file (MZ+PE, ELF, ZIP, RAR, 7z, PDF, <script)
  skMetadata    PNG tEXt/zTXt/iTXt, JPEG comments, large APPn       info (notice when large)
  skXattr       Linux extended attributes (where it was             info
                downloaded: user.xdg.origin.url)
  skAltStream   Windows NTFS alternate data streams                 info / notice
                ("Zone.Identifier" = came from the internet)
```

```nim
import protocols/hidden/sidestreams
var r = scanSideStreams("/tmp/cat.png", hash = sha256Hex)   # hash: any bytes -> hex proc
if r.ok:
  for f in r.value.findings: echo f.level, "  ", f.name, " at ", f.offset
  echo r.value.digest        # a SHA-256 to look up on VirusTotal (later)
```

The hash is a hook because hashing is Tyr-Crypto's job (agents/BORDERS.md); pass
`nil` for none. At most `MaxScanBytes` (256 MiB) of a file are read.

**Def. H2 (hidden message, LSB).** The last bit of each colour number of a pixel changes
the colour by 1 in 255; nobody sees it. Eight such bits are one byte of a message.
**Def. H3 (pattern).** Which bits, in which order (rows or columns first, which colours,
one or two bits, or a password-chosen walk). Tools differ, so a reader tries them all.

```text
  pattern          slots                              written by
  ───────────────  ─────────────────────────────────  ─────────────────────────────
  lsb-rgb          last bit of R, G, B, rows first    most LSB tools, zsteg b1,rgb
  lsb-rgba         R, G, B and A                      tools that use alpha
  lsb-red/-green/  one colour only                    stegano, zsteg b1,r / g / b
    -blue
  lsb2-rgb         last TWO bits of R, G, B           zsteg b2,rgb
  lsb-rgb-columns  columns first                      zsteg ...,yx
  lsb-keyed        every k-th slot from a start,      this library: needs the password
                   both from a password                 to read
```

What we write is framed so a reader can check it (Def. 4 in `stego.nim`):

```text
  "ATSG"  version  kind  length (4, big end first)  message ...  crc32 (4)
   4 B     1 B     1 B   4 B                         length B    4 B
                   0 = message, 1 = watermark (an owner or author line)
```

```nim
import protocols/hidden/stego
var P = Pixels(w: 640, h: 480, rgba: pixels)       # 4 bytes a pixel, rows first
discard P.embed("(c) me 2026", spLsbBlue, mkWatermark)
for hit in scanStego(P): echo hit.pattern, " ", hit.container, " ", hit.text
```

`scanStego` also recognises what other tools leave: python stegano's `"12:hello..."`,
a file (PNG, ZIP, PDF ...) and plain text from the first bit on. It is not encryption,
and LSB data lives only in LOSSLESS files (PNG, BMP, lossless WebP); JPEG hiding tools
(steghide, outguess) work in the JPEG's own numbers and are not read.

**Def. H4 (relay).** Every scan that names its file is ALSO noted in one list per
program (`protocols/hidden/relay.nim`, guarded by a lock: scans run on worker threads).
Atlas-Titlebar reads it and shows an inspector in the title bar, so a program that reads
files with Fylgia gets that view without drawing it. Importing `relay` switches it on
(it fills the two listener hooks the scanners call); `scanStego` relays only when given
`path = ...`.

```text
  scanSideStreams(path) ──┐
  scanStego(P, path=path) ┴──▶ relay ──▶ relayVersion() moved? ──▶ relayEntries()
```

Tests: `evaluation/tests/test_hidden.nim` (clean, appended ZIP, program in a GIF,
garbage and cut files, every pattern there and back, wrong password, damaged crc).

## Layout

The old `level1` / `level2` buckets have been removed. Shared modules now live
under `src/protocols/` by function instead of by abstract dependency level.

Core regression coverage lives in `evaluation/tests/`, while some modules still keep
focused inline checks behind `-d:test`.

To test everything, first, go into a folder of your choice, make sure you have git installed and:

```bash
git clone --recurse-submodules https://github.com/siriuslee69/Fylgia-Utils
```

The shared pragma repo `Rune-Pragmas` lives in `submodules/Rune-Pragmas`.
If we cloned without `--recurse-submodules`, we fill it in with:

```bash
git submodule update --init submodules/Rune-Pragmas
```

Every routine carries a `role` pragma, which comes from that repo.

Then inside this directory we can call the tests in different ways.

```bash
nimble test                     # every file in evaluation/tests/
nimble smoke                    # only the smoke test
nimble runModuleTests           # the inline `-d:test` checks inside src/ modules
nimble runModuleTests weights   # only modules whose path holds "weights"
```

Compiled test programs land in `build/`, which git ignores.

If we don't want to use nimble, we can provide the flags manually:

```bash
nim c -d:test -r src/protocols/math/weights.nim
```

## Warning

Use at your own risk. Subject to change. 

## Issue Playbook

- Symptom: `nimble autopush` falls back to the generic commit message.
- Cause: No `Commit Message:` line found in `agents/PROGRESS.md`.
- Workaround: Add or update the `Commit Message:` line in `agents/PROGRESS.md` before running `nimble autopush`.

- Symptom: Unexpected binary files appear next to sources after local test runs.
- Cause: Running `nim c -r` by hand writes the program beside the `.nim` file.
- Workaround: Run tests through nimble (they write into `build/`). `.gitignore` also ignores every file without an extension, which is what Nim programs are on Linux.

- Symptom: `nimble test` fails before compilation with a Nimble metadata write error.
- Cause: Local environment cannot write Nimble cache data in the user profile.
- Workaround: Fix local write permissions for the Nimble home/cache directory, then rerun `nimble test`.
