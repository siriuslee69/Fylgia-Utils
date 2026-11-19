## ------------------------------------------------------------------
## who <- ONE name for one sender (class 5: WRONG WHO)
## ------------------------------------------------------------------
##
## Def. 1 (sender): the party a limit or a trust is about. NOT a socket address:
##   a customer who owns an IPv6 line owns 2^64 of those, and a machine that
##   listens on "::" sees an IPv4 sender as "::ffff:a.b.c.d".
## Def. 2 (who): the one text that stands for a sender, built in this module and
##   nowhere else. Every table of limits and every table of trust is keyed by a
##   `Who`, never by a raw host string, so the cap "3 per sender" cannot be
##   walked around by changing the address inside the same customer's line.
##
##   what arrives                          Who
##   ------------------------------------  --------------------------------
##   203.0.113.7                           203.0.113.7
##   ::ffff:203.0.113.7                    203.0.113.7          (same machine)
##   2001:db8:1:2:a:b:c:d                  2001:...:0002:0000:0000:0000:0000/64
##   2001:db8:1:2:f:f:f:f                  the same text: ONE sender
##   a key id (bytes)                      k:<hex of the id>    (trust, not limits)
##
## A limit counts addresses (`whoOfAddress`). Trust follows a key (`whoOfKey`):
## a key proves itself, an address proves nothing. They never meet in one table.

import std/[hashes, strutils]

import runePragmas
import ./address

type
  Who* {.role: preparedData.} = object
    ## `key` is private: only the two routines below can fill it.
    key: string

proc whoOfAddress*(host: string): Who {.role: sanitizer.} =
  ## host: a sender's address as text, with no port. The same customer gives the
  ## same `Who`; text that is not an address stands for itself.
  result.key = hostGroupKey(host)

proc whoOfKey*(keyId: openArray[byte]): Who {.role: sanitizer.} =
  ## keyId: the public id of a key (a hash, never the secret). The text starts
  ## with `k:` so it can never equal an address group.
  var
    s: string = "k:"
    i: int = 0
  while i < keyId.len:
    s = s & toHex(int(keyId[i]), 2).toLowerAscii()
    i = i + 1
  result.key = s

proc `==`*(a, b: Who): bool {.role: parser.} =
  ## a/b: the same sender.
  result = a.key == b.key

proc hash*(w: Who): Hash {.role: parser.} =
  ## w: for tables keyed by a sender.
  result = hash(w.key)

proc `$`*(w: Who): string {.role: helper.} =
  ## w: the sender, for a log line.
  result = w.key

proc isKey*(w: Who): bool {.role: parser.} =
  ## w: true when this sender was named by a key, not by an address.
  result = w.key.startsWith("k:")
