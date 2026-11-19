# Borders

job: small helpers every repo of the workspace reuses unchanged: bytes, time, ids, text rules, threads, vectors, and the types that mark something a stranger sent as checked (`intake`: Bounded, Who, Admitted).
not its job: anything about a protocol or its bytes on the wire -> Bifrost. Keys, hashes, ciphers -> Tyr. Storage -> Geist. Sending and receiving -> Nebel. What counts as a violation of a rule (the findings) -> Otter. The pragmas -> Rune-Pragmas. The promises a routine makes -> Var-Invariants.
never imports: nebel, bifrost, geist, tyr, fjord, otter, torii, atlas, avalon
may be imported by: every repo

The `intake` types are here because four repos need the same ones (Bifrost, Nebel, Fjord, Torii) and
none of them may import another (WORKFLOW.md 2, question 4). A type that needs a Bifrost or a
Nebel type does not belong here.
