# ===========================================
# | Fylgia Utils - Time Helpers              |
# |-----------------------------------------|
# | Normalize timestamps and formatting.     |
# ===========================================

import std/times
import runePragmas
import var_invariants

proc nowUtc*(): DateTime {.role: dataFetcher.} =
  ## Return the current UTC time.
  result = now().utc

proc epochSeconds*(): int64 {.role: dataFetcher.} =
  ## Return the current UTC epoch time in seconds.
  result = getTime().toUnix

proc isoTimestamp*(): string {.role: helper.} =
  ## Return an ISO-8601 timestamp string in UTC.
  var
    t0: DateTime = nowUtc()
  result = t0.format("yyyy-MM-dd'T'HH:mm:ss'Z'")

proc partsOf*(t: DateTime): tuple[hour, minute, wday, month, day: int]
    {.role: helper,
  givesRun: result.hour >= 0 and result.hour <= 23 and
    result.minute >= 0 and result.minute <= 59 and
    result.wday >= 0 and result.wday <= 6 and
    result.month >= 1 and result.month <= 12 and
    result.day >= 1 and result.day <= 31
.} =
  ## The five numbers a clock shows, from one time t.
  ## hour 0..23, minute 0..59, wday 0..6 (0 = Sunday), month 1..12, day 1..31.
  result.hour = t.hour
  result.minute = t.minute
  result.wday = (ord(t.weekday) + 1) mod 7
  result.month = ord(t.month)
  result.day = t.monthday

proc nowParts*(): tuple[hour, minute, wday, month, day: int]
    {.role: dataFetcher.} =
  ## The local clock now (not UTC), in the form partsOf gives.
  result = partsOf(now())
