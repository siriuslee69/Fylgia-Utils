# To do

What is still to do in this repo. Rules: Agent-Conventions/WORKFLOW.md, section 8.
An item that is done is removed here and named in PROGRESS.md.


- [ ] Otter's report for this repo is not worked off: 19 hand-made answer shapes (text_query/ops, intake/address), 24 nested places (io/config_io, math/vector_space), 10 routines without a role, 13 public routines nobody calls, `VectorSpace.scaled` never read, no Installation section in the README.
  why: every other repo imports this one; what is hard to read here is hard to read everywhere.
  start: ../Otter-RepoEvaluation/tools/agent_hooks/otter-gate.sh --force .
  done when: the gate prints no finding.
  needs: nobody
  plan: `otter-repo-graph fix answers . --write` first, then the callers in Bifrost, Geist and Nebel on their next pin; then the nesting in config_io.

- [ ] One hex-digit helper is written twice: `hexDigitValue` in Gaia-UIKit (src/gaia_uikit/color/hct.nim) and `hexVal` in Wald-GitForge (src/server/httpmsg.nim).
  why: two copies of one table drift; a fix in one repo is missing in the other.
  start: grep -rn "hexDigitValue\|proc hexVal" --include=*.nim /mnt/temp/CodingMain/Gaia-UIKit/src /mnt/temp/CodingMain/Wald-GitForge/src
  done when: one helper lives in this repo (a small module, e.g. src/fylgia_utils/hex_digits.nim) and both callers import it on their next pin
  needs: nobody
  plan: add the helper here with a test for every digit, both cases, and a non-hex byte; the two repos switch to it in their own commits (no copy is kept).

- [ ] The TOML reader (`parseTomlNode`, src/protocols/io/config_io.nim, through `splitTomlKeyValue` -> `strip`) raises IndexDefect on text that is not UTF-8.
  why: Geist's `parseDoc` catches only ordinary errors (CatchableError), so the defect escapes into the program that reads a stranger's file. Gaia-UIKit now refuses non-UTF-8 text before the reader (look.nim), but every other reader of TOML is exposed.
  start: `parseTomlNode("60\xff=B#[ 8s\n2\xff\x00Ec")` raises IndexDefect "index -1 not in 0 .. 2" (checked 2026-12-19 in Gaia-UIKit's nix shell; `dark = true\nseed = "\xff"\n` does not raise)
  done when: parseTomlNode returns an error (never raises) for every byte string, and a test feeds it random bytes including 0x80-0xFF
  needs: nobody
  plan: check `validateUtf8` first inside parseTomlNode and return the error; then a random-bytes test. Callers in Geist, Gaia-UIKit and Gaia-Settings need no change after the pin.

- [ ] Add one shared hexDigitValue(c: char): int (its value, -1 when c is not a hex digit).
  why: Wald-GitForge (src/server/httpmsg.nim, hexVal) and Gaia-UIKit (src/gaia_uikit/color/hct.nim, hexDigitValue) each write it out, and two copies drift apart.
  start: /mnt/temp/CodingMain/Otter-RepoEvaluation/tools/agent_hooks/dup-check.sh --workspace .
  done when: Wald-GitForge and Gaia-UIKit import it, and dup-check shows no ELSEWHERE line for it.
  needs: nobody
  plan: add the helper to a small module here with a test for every digit and for the non-digits around them; then each repo drops its copy and imports this one.

- [ ] Gaia-LockScreen and Gaia-SystemUI still carry their own copy of `nowParts` (the clock as five numbers).
  why: two copies of one clock routine drift apart; the Gaia copies and `partsOf` must agree on the weekday form (0 = Sunday).
  start: grep -rn "proc nowParts" /mnt/temp/CodingMain/Gaia-LockScreen/src /mnt/temp/CodingMain/Gaia-SystemUI/src /mnt/temp/CodingMain/Gaia-Launcher/src
  done when: no Gaia-* repo defines `nowParts`; each one has the line `import protocols/time/time_utils` (or the Fylgia path it already uses) and calls `nowParts()` from it
  needs: nobody
  plan: Phase 2 of the Gaia shared-copy move, in each Gaia repo's own commit: delete the local proc, keep the import. Phase 2 needs the Fylgia-Utils pin moved to the commit that adds it.
