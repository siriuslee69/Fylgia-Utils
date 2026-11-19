# To do

What is still to do in this repo. Rules: Agent-Conventions/WORKFLOW.md, section 8.
An item that is done is removed here and named in PROGRESS.md.

- [ ] `intake` has no `Budget` yet (class 6 of Nebel's docs/attack_classes.md: "open only through an owner that holds a ceiling and a deadline").
  why: sockets, files, threads and table rows are still opened with a ceiling written next to each use (Fjord's mail loop, the forwarder's places); a new place can forget it.
  start: grep -n "Budget" ../Nebel-DecentralizedDB/docs/attack_classes.md
  done when: `src/protocols/intake/budget.nim` exists with tests, and Fjord's mail loop or Nebel's forwarder uses it (a type with no user is dead code).
  needs: nobody
  plan: write it together with its first user (Fjord's conversations: 64 open, 3 per sender, deadlines), so the shape comes from a real call. Keep the count only; a ticket carries its own deadline, and the owner finds late ones by scanning its own table (computation, not memory).
