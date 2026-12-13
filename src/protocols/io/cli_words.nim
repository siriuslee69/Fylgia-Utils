## ======================================================================
## | CLI Words <- what every command line program here does the same way  |
## |--------------------------------------------------------------------|
## |   a table of words     Command[P]: the word, how many words must    |
## |                        follow, the routine that answers             |
## |   finding one          commandAt(C, "list") -> its place, or -1     |
## |   a secret             secretFrom(file, typed): the file wins       |
## |   a long secret        typedOrAsked(typed, what): asked for when it |
## |                        was not given                                |
## ======================================================================
##
## Example 1:
##
##   type NoteCommand = Command[proc(args: seq[string]) {.nimcall.}]
##   const words = [NoteCommand(name: "add", needs: 1, run: doAdd)]
##   words[words.commandAt("add")].run(args)

import std/[os, strutils]

import runePragmas

type
  Command*[P] {.role: configurator, tag: "cli|types".} = object
    ## One word typed after the program's name.
    name*: string
    needs*: int
      ## How many words must follow it.
    run*: P

proc commandAt*[P](C: openArray[Command[P]], name: string): int {.role: parser,
    tag: "cli|parsing".} =
  ## C/name: where the word is in the table, or -1.
  var
    i: int = 0
  result = -1
  while i < C.len and result < 0:
    if C[i].name == name:
      result = i
    i = i + 1

proc secretFrom*(file, typed: string, what: string = "password"): string {.
    role: sanitizer, input: user, tag: "cli|read".} =
  ## file: a file holding the secret, or "". typed: the secret from the command
  ## line, or "". what: its name in the error.
  ##
  ##   file given, there     its text, without the line end  (wins: a typed
  ##   file given, missing   raises IOError                   secret is in the
  ##   no file               `typed`, maybe ""                process list)
  if file.len == 0:
    return typed
  if not fileExists(file):
    raise newException(IOError, "no " & what & " file at " & file)
  result = readFile(file).strip()

proc typedOrAsked*(typed, what: string): string {.role: dataFetcher,
    input: user, tag: "cli|read".} =
  ## typed: the words from the command line, or "" -> asked for, so they stay
  ## out of the shell's history. what: what to ask for.
  if typed.len > 0:
    return typed
  stdout.write(what, ": ")
  stdout.flushFile()
  result = stdin.readLine().strip()
