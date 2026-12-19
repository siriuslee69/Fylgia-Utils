## ------------------------------------------------------------------
## now_parts <- the local clock as five plain numbers
## ------------------------------------------------------------------
##
##   Run:  nim c -r examples/now_parts.nim     (or: nimble runExamples)
##
##   Your program                          what you get
##   ────────────────────────────────────  ───────────────────────────────────
##   let p = nowParts()                    p.hour    0 .. 23
##                                         p.minute  0 .. 59
##                                         p.wday    0 .. 6   (0 = Sunday)
##                                         p.month   1 .. 12
##                                         p.day     1 .. 31
##
##   A fixed time works the same way, which is how tests check it:
##
##     partsOf(dateTime(2026, mDec, 25, 13, 45, 7, zone = utc()))
##       -> hour 13, minute 45, wday 5 (Friday), month 12, day 25

import std/times
import ../src/protocols/time/time_utils

proc main() =
  var
    p: tuple[hour, minute, wday, month, day: int] = nowParts()
    xmas: tuple[hour, minute, wday, month, day: int] =
      partsOf(dateTime(2026, mDec, 25, 13, 45, 7, zone = utc()))
  echo "now:       ", p.hour, ":", p.minute, " wday ", p.wday,
    " month ", p.month, " day ", p.day
  echo "25 Dec 2026 at 13:45 -> wday ", xmas.wday, " (5 = Friday)"

main()
