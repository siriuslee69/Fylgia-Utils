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
