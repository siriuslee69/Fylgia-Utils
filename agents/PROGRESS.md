# Progress

## Next step (for whoever continues)

Phase 2 of the Gaia shared-copy move: Gaia-LockScreen and Gaia-SystemUI (and the copy in
Gaia-Launcher, if any) switch from their own `nowParts` to
`import protocols/time/time_utils` (see agents/TODO.md). Nothing else is open here.

Commit Message: threads: a crew that stays, errands, await

## 2026-12-24 `threads`: crew, errand, errand_async

Why: every `parallelMap` started and ended up to 31 threads (290 microseconds before any
work). Now helpers stay (33). And there was no shared way to take ONE long job off a
thread that must not wait; Geist, Nebel and Atlas each had their own. No separate repo:
threads are in this charter already, and a second engine would mean a second budget.
Looked into and NOT true: that the old engine leaked. Both level off at the same memory.

## 2026-12-24 `math/crc32`

Why: `crc32` stood inside `hidden/stego.nim` and took one bit per step. Verdandi-VersionControl
sums every object of a git pack. Now a module with tables, and `before` to go on from an earlier
sum. `stego` imports it and still exports it, so no caller changes.

## 2026-12-23 `answer`: one short way to hand a failure upwards

Why: Nebel, Geist and Bifrost hold about 1200 hand-written exits
(`if not got.ok: return refuse[T](got.err)`). `orReturn` is that in one word.
Four templates, no macro. `failedIf(text)` turns a noted problem
("" = none) into an Outcome. Tests: test_answer (13).

## 2026-12-19 `nowParts` (Gaia phase 1)

Why: Gaia-LockScreen and Gaia-SystemUI each had the same clock-to-numbers routine.
Now `time_utils` has it: `partsOf(t)` is the pure part (fixed time in, numbers out);
`nowParts()` reads the local clock. Same field names as the Gaia copies, so the swap
is one import line.

- `partsOf` promises its ranges with `givesRun` (Var-Invariants; checked at run time).
- Var-Invariants is a submodule now (`submodules/Var-Invariants`, pinned at c1014b0,
  pushed to origin/nightly). config.nims puts it on the path, sibling clone first.
- Tests: test_time_parts (6). All 13 test files under evaluation/tests pass, run one by one.
- Example: examples/now_parts.nim.
- Not tested: a DateTime with a broken field (ContractDefect path). std/times keeps its
  fields private, so a test cannot build one; a day that does not exist is refused first.

## Earlier

Commit Message: threads: a crew that stays, errands, await

## 2026-12-24 `threads`: crew, errand, errand_async

Why: every `parallelMap` started and ended up to 31 threads (290 microseconds before any
work). Now helpers stay (33). And there was no shared way to take ONE long job off a
thread that must not wait; Geist, Nebel and Atlas each had their own. No separate repo:
threads are in this charter already, and a second engine would mean a second budget.
Looked into and NOT true: that the old engine leaked. Both level off at the same memory.

## 2026-12-13 `le_bytes`, `cli_words`

```text
  io/le_bytes    numbers, texts, hex and sized fields as bytes. Was written out in
                 Bifrost (byte_codec), Geist (boxframe, format), Nebel (le_bytes) and
                 here (byte_utils, which now hands on this module)
  io/cli_words   Command[P] + commandAt, secretFrom (password file), typedOrAsked.
                 Was written out in Geist and twice in Nebel
```

Every `take...` refuses what reaches past the end. `unhex` also refuses `_` and `0x`, which
parseHexInt lets through. Tests: test_le_bytes (5). test_hidden did not compile (a missing
import path): fixed. `nimble test` exit 0.

## 2026-12-05 `Answer[T]` (containers/answer.nim)

Why: Bifrost, Nebel and Geist each answer "did it work, and what came out" in their own shape
(about 20 named result objects and 40 tuple shapes in Bifrost alone). One generic lives here,
the lowest piece all three import. `bounded` now answers `Answer[Bounded]`; the old
`BoundedResult` tuple is gone (no alias). Tests: test_answer (3), test_intake unchanged and green,
examples/intake_decoder runs; `nimble test` 71 OK, 0 failed.

## 2026-11-20 `Budget` is not built

Decision, with the reason: class 6 of Nebel's docs/attack_classes.md wanted a `Budget` type
(ceiling + deadline). Read against Fjord's mail loop, the first user it was meant for, the
loop already counts its conversations by scanning its own table (`liveCount`, `hostCount`),
and every conversation carries its own clock. A type here would only wrap a comparison, which
CONVENTIONS.md says not to do, and a stored count can drift from the table it counts. The waits
are held by Otter's NO DEADLINE finding instead. The TODO item for it is removed.

## 2026-11-19 (evening) `src/protocols/intake`

Why: Nebel's docs/attack_classes.md groups 108 attack rows into eight habits; the three biggest
(a number from outside sizes something; work before proof; checked one way, used another) are
fixed by types that only a checking routine can make. Four repos need the same ones, so they
live in the lowest piece they all import (WORKFLOW 2, question 4).

```text
  file           what                                                         tests
  -------------  -----------------------------------------------------------  ---------------------
  address.nim    IPv4/IPv6 reader, `::ffff:` folding, hostGroupKey            test_intake_address (12)
                 (moved from Bifrost relay/restriction_address.nim)
  bounded.nim    Limit, Bounded, bounded(), boundedSeq/String, `for i in b`   test_intake (5)
  who.nim        Who: whoOfAddress (an IPv6 /64 is one), whoOfKey             test_intake (4)
  admitted.nim   Proof, Admitted, admit() (tag "door"), atLeast               test_intake (1)
  (compiler)     Bounded(n: 5), Who(key: ..), Admitted(..) do not compile     test_intake "refused"
```

Not here yet: `Budget` (TODO: written with its first user, so the shape comes from a real call).
Examples: examples/intake_decoder.nim (run: honest list read, 65535 entries refused).

Features (Planned):
- More reusable validation presets for additional app types.

Features (Done):
- `auto_thread`: `parallelMap`, `parallelRange` and the `together:` block,
  all drawing on one shared thread budget (FYLGIA_THREADS, setThreadLimit,
  -d:fylgiaNoThreads). Failures come home as `ThreadJobError`. Tested
  threaded, serial, with --threads:off and under -fsanitize=thread.
- `execCmdShared`: std/osproc pipes lack close-on-exec, so programs started
  from several threads at once fail (`Bad file descriptor`) or hang; this
  lets one through at a time.
- `cloudNodes` works out who is within reach of whom once (one row per
  core) instead of every round: same clumps, 3.5 s -> under 0.1 s on Tyr.
- Every routine declares a `role` (from the shared Rune-Pragmas submodule),
  every routine has a written return type, and every value is assigned to
  `result` instead of being returned implicitly.
- Helpers for bytes/base64, time, ids, JSON payloads and text validation.
- Generic limit helpers for strings and ranges.
- Config TOML reader/writer that refuses ambiguous input.
- `vector_space`: the room-and-distance maths Otter imports.
- Tests in `evaluation/tests/`, compiled into `build/`.
- `autopush`, `switch`, and `applyNightly` copied from Proto-RepoTemplate.

Features (In Progress):
- None.

Notes:
- Last change/problem: the repo still used the removed `.iron/` layout -
  `tests/` at the root, `autopush` reading `.iron/PROGRESS.md`, and a
  nimble file that required owlkettle and illwill although no module
  imports either.
- Fix: moved `tests/` to `evaluation/tests/`, progress to `agents/`,
  copied the template git tasks, dropped the two unused requirements,
  and ran `nimble test`, `nimble smoke` and `nimble runModuleTests` - all pass.
- Commit history older than one month was squashed into a single
  starting commit on 2026-09-23.
- Roles: added `Rune-Pragmas` as `submodules/Rune-Pragmas` and put its
  `meta/` folder on the path from `config.nims`. Every proc and func got a
  `{.role: ...}`. Procs with no return type got `: void`. `return value`
  became `result = value` (a bare `return` is kept for early exits).
  Small `let`s in the procs touched became `var`s with defaults.
- Still open (found by Otter, not part of this change): nesting depth
  in `vector_space`, `config_io` and `ops`; file layout in `config_io`;
  `let` and `var` lines inside `test` bodies; a placeholder flag on
  `nextCounter` in `id_utils`. That routine is a real counter, so the flag
  is probably wrong, but the cause is not checked yet.
- Check: `nimble test` and `nimble runModuleTests` both pass (18 inline
  checks). Consumers of this library now need `Rune-Pragmas` on the path,
  which the submodule provides.

## Session 2026-12-07: hidden data (side streams, messages in pictures)

The user asked for side-stream detection for every file an app opens, as a Fylgia API
used wherever third-party data is read, and for hidden-message reading and writing in
pictures (several patterns, all scanned, one chosen for writing). Both are plain Nim,
no window, so every program can call them; Atlas-ImageViewer is the first caller.

- src/protocols/hidden/sidestreams.nim: scanSideStreams / scanBytes, format ends of PNG,
  JPEG, GIF, WebP, BMP, PDF; signatures; xattrs (Linux) and NTFS streams (Windows);
  the hash is a hook (hashing is Tyr's border).
- src/protocols/hidden/stego.nim: 8 patterns, both bit orders, the ATSG container with
  crc32, embed / writeRaw / readAtlas / scanStego.

Verified (as run): evaluation/tests/test_hidden.nim 10 [OK]; `nim check --os:windows`
of sidestreams.nim clean; the umbrella module compiles.
