# To do

What is still to do in this repo. Rules: Agent-Conventions/WORKFLOW.md, section 8.
An item that is done is removed here and named in PROGRESS.md.


- [ ] Otter's report for this repo is not worked off: 19 hand-made answer shapes (text_query/ops, intake/address), 24 nested places (io/config_io, math/vector_space), 10 routines without a role, 13 public routines nobody calls, `VectorSpace.scaled` never read, no Installation section in the README.
  why: every other repo imports this one; what is hard to read here is hard to read everywhere.
  start: ../Otter-RepoEvaluation/tools/agent_hooks/otter-gate.sh --force .
  done when: the gate prints no finding.
  needs: nobody
  plan: `otter-repo-graph fix answers . --write` first, then the callers in Bifrost, Geist and Nebel on their next pin; then the nesting in config_io.
