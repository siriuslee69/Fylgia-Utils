## ------------------------------------------------------------------
## relay <- every hidden-data scan of this program, in one list,
##          for whoever shows it (Atlas-Titlebar's inspector)
## ------------------------------------------------------------------
##
## A program that reads files with `scanSideStreams` or `scanStego(...,
## path = ...)` does not have to show the results itself: each result is
## noted here as well, under the file's path. A title bar (or any other
## part) asks for the list and shows it.
##
##   worker thread                       window
##   scanSideStreams("cat.png") ──┐
##   scanStego(P, path = "cat.png")┴─▶ relay ──▶ relayVersion() changed?
##                                              relayEntries() -> show them
##
## Def. 1 (entry): what is known about one file: its side streams, the
##   messages found in its pixels, and whether each was scanned at all.
##
## The list keeps the newest MaxEntries files; reading it hands out a
## copy. A lock guards it, because scans run on worker threads.

import std/locks
import runePragmas
import sidestreams, stego

type
  RelayEntry* {.role: preparedData, expectedCount: [0, 256], lifeCycle: lcSession.} = object
    ## what one file showed, as far as it was scanned
    path*: string
    side*: SideReport
    sideScanned*: bool
    hits*: seq[StegoHit]
    pixelsScanned*: bool
    pixelsNote*: string    ## why the pixels were not scanned, when they were not

const
  MaxEntries* = 256

var
  RelayLock: Lock = default(Lock)
  Entries {.guard: RelayLock.}: seq[RelayEntry] = @[]
  Version {.guard: RelayLock.}: int = 0

initLock(RelayLock)

proc findOrAdd(path: string): int {.role: helper.} =
  ## path -> its place in Entries, made when new. Called under the lock.
  {.gcsafe.}:
    {.locks: [RelayLock].}:
      result = -1
      for i in 0 ..< Entries.len:
        if Entries[i].path == path: return i
      if Entries.len >= MaxEntries: Entries.delete(0)
      Entries.add(RelayEntry(path: path))
      result = Entries.high

proc noteSide*(path: string; R: SideReport) {.role: truthBuilder.} =
  ## path/R: a side-stream report goes into the list.
  if path.len == 0: return
  {.gcsafe.}:
    withLock RelayLock:
      var i: int = findOrAdd(path)
      Entries[i].side = R
      Entries[i].sideScanned = true
      inc Version

proc notePixels*(path: string; H: seq[StegoHit]; note: string = "") {.role: truthBuilder.} =
  ## path/H/note: what a pixel scan found (or why there was none).
  if path.len == 0: return
  {.gcsafe.}:
    withLock RelayLock:
      var i: int = findOrAdd(path)
      Entries[i].hits = H
      Entries[i].pixelsScanned = note.len == 0
      Entries[i].pixelsNote = note
      inc Version

proc relayVersion*(): int {.role: parser.} =
  ## A number that grows with every change: poll it, redraw when it moved.
  {.gcsafe.}:
    withLock RelayLock:
      result = Version

proc relayEntries*(): seq[RelayEntry] {.role: parser.} =
  ## A copy of every entry, oldest first.
  {.gcsafe.}:
    withLock RelayLock:
      result = Entries

proc relayClear*() {.role: actor.} =
  ## Forgets every entry (a program that closes all its files).
  {.gcsafe.}:
    withLock RelayLock:
      Entries.setLen(0)
      inc Version

proc worstOf*(E: RelayEntry): SideLevel {.role: parser.} =
  ## E -> the most worrying level: a found message counts as a notice.
  result = E.side.worst()
  if E.hits.len > 0 and result < slNotice: result = slNotice

proc sideHeard(path: string; R: SideReport) {.nimcall, gcsafe.} = noteSide(path, R)
proc pixelsHeard(path: string; H: seq[StegoHit]) {.nimcall, gcsafe.} = notePixels(path, H)

# Importing this module is what switches the relay on: from now on every
# scan that names its file lands in the list.
OnSideReport = sideHeard
OnPixelScan = pixelsHeard
