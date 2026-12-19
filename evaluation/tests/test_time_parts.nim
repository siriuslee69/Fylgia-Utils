## ------------------------------------------------------------------
## Time-parts tests <- partsOf turns a time into five numbers; nowParts reads the clock
## ------------------------------------------------------------------
##   Fixed times in, numbers out. Edge cases: midnight, the last second of
##   the year, Sunday (wday 0), leap day. Garbage: a day that does not exist
##   is refused by dateTime itself (an AssertionDefect), before partsOf runs.

import std/[times, unittest]
import ../../src/protocols/time/time_utils

suite "time parts":
  # {.testKind: tkUnit, covers: "partsOf".}
  test "a fixed afternoon gives its five numbers":
    var
      p: tuple[hour, minute, wday, month, day: int] =
        partsOf(dateTime(2026, mDec, 25, 13, 45, 7, zone = utc()))
    check p.hour == 13
    check p.minute == 45
    check p.wday == 5    # 25 December 2026 is a Friday
    check p.month == 12
    check p.day == 25

  # {.testKind: tkEdgeCase, covers: "partsOf".}
  test "midnight on a Sunday: hour 0 and wday 0 (0 = Sunday)":
    var
      p: tuple[hour, minute, wday, month, day: int] =
        partsOf(dateTime(2026, mDec, 20, 0, 0, 0, zone = utc()))
    check p.hour == 0
    check p.minute == 0
    check p.wday == 0
    check p.day == 20

  # {.testKind: tkEdgeCase, covers: "partsOf".}
  test "the last second of the year stays inside its ranges":
    var
      p: tuple[hour, minute, wday, month, day: int] =
        partsOf(dateTime(2026, mDec, 31, 23, 59, 59, zone = utc()))
    check p.hour == 23
    check p.minute == 59
    check p.wday == 4    # Thursday
    check p.month == 12
    check p.day == 31

  # {.testKind: tkEdgeCase, covers: "partsOf".}
  test "29 February of a leap year is day 29 of month 2":
    var
      p: tuple[hour, minute, wday, month, day: int] =
        partsOf(dateTime(2028, mFeb, 29, 12, 0, 0, zone = utc()))
    check p.month == 2
    check p.day == 29

  # {.testKind: tkEdgeCase, covers: "partsOf".}
  test "a day that does not exist is refused before partsOf sees it":
    # std/times asserts the day: an AssertionDefect, so partsOf never runs
    expect AssertionDefect:
      discard dateTime(2026, mFeb, 30, 0, 0, 0, zone = utc())

  # {.testKind: tkUnit, covers: "nowParts".}
  test "nowParts reads the local clock inside its ranges":
    var
      p: tuple[hour, minute, wday, month, day: int] = nowParts()
    check p.hour >= 0 and p.hour <= 23
    check p.minute >= 0 and p.minute <= 59
    check p.wday >= 0 and p.wday <= 6
    check p.month >= 1 and p.month <= 12
    check p.day >= 1 and p.day <= 31
