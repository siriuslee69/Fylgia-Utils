# To do

What is still to do in this repo. Rules: Agent-Conventions/WORKFLOW.md, section 8.
An item that is done is removed here and named in PROGRESS.md.


- [ ] Little-endian byte reading and writing is written again in Geist, Nebel and Bifrost.
  why: six copies of one length check; a fix in one (a read past the end) does not reach the others.
  start: otter-repo-graph kinds Bifrost-ExchangeProtocols Nebel-DecentralizedDB Geist-Database Fylgia-Utils | sed -n '/^TWINS/,/^ANSWER/p'
    (Geist format.nim addU32/addU64, boxframe.nim getLE/putLE; Nebel le_bytes.nim takeLE/addLE;
    Bifrost byte_codec.nim readText, bfx2/reader.nim, archive/level2/letters.nim)
  done when: TWINS ACROSS lists none of them.
  needs: nobody
  plan: one reader/writer here (a cursor that refuses a read past the end, put/take for u8..u64),
    then each repo imports it and its copy goes, bottom first: Geist, Bifrost, Nebel.
