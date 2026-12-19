# =========================================
# | Fylgia Config IO Tests                 |
# |---------------------------------------|
# | TOML and JSON config root regression. |
# =========================================

import std/[json, os, unittest]
import runePragmas
import ../../src/fylgia_utils

proc tempConfigPath(name: string): string {.role: helper.} =
  result = joinPath(getTempDir(), name)

suite "Fylgia config io":
  test "TOML parser handles nested tables and array tables":
    var
      raw: string = ""
      node: JsonNode = default(JsonNode)
    raw = """
title = "demo"

[runtime]
profileId = "profile-a"
tcpPort = 5050

[[contacts]]
userId = "alice"
alias = "A"

[[contacts]]
userId = "bob"
alias = "B"
"""
    node = parseTomlNode(raw)
    check node["title"].getStr() == "demo"
    check node["runtime"]["profileId"].getStr() == "profile-a"
    check node["runtime"]["tcpPort"].getInt() == 5050
    check node["contacts"].len == 2
    check node["contacts"][1]["userId"].getStr() == "bob"

  test "TOML render roundtrips nested object arrays":
    var
      node: JsonNode = newJObject()
      rendered: string = ""
      reparsed: JsonNode = default(JsonNode)
      owner: JsonNode = default(JsonNode)
    node["profileId"] = %"default"
    node["owners"] = newJArray()
    owner = newJObject()
    owner["ownerId"] = %"owner-a"
    owner["displayName"] = %"Owner A"
    owner["twoFactor"] = %* {
      "enabled": true,
      "algo": "tfaBlake3",
      "digits": 6
    }
    node["owners"].add(owner)
    rendered = renderTomlNode(node)
    reparsed = parseTomlNode(rendered)
    check reparsed["profileId"].getStr() == "default"
    check reparsed["owners"].len == 1
    check reparsed["owners"][0]["twoFactor"]["algo"].getStr() == "tfaBlake3"

  test "generic config writer respects TOML extension":
    var
      p: string = tempConfigPath("fylgia_config_io_test.toml")
      node: JsonNode = %* {"mode": "toml", "retry": 3}
      loaded: JsonNode = default(JsonNode)
    if fileExists(p):
      removeFile(p)
    writeConfigNode(p, node)
    loaded = readConfigNode(p)
    check loaded["mode"].getStr() == "toml"
    check loaded["retry"].getInt() == 3
    if fileExists(p):
      removeFile(p)

  test "TOML parser rejects unterminated quoted table paths":
    expect ValueError:
      discard parseTomlNode("""
[runtime."broken]
tcpPort = 5050
""")

  test "TOML parser rejects empty dotted table path segments":
    expect ValueError:
      discard parseTomlNode("""
[runtime..broken]
tcpPort = 5050
""")
    expect ValueError:
      discard parseTomlNode("""
[]
tcpPort = 5050
""")

  test "TOML parser rejects duplicate keys instead of overwriting":
    expect ValueError:
      discard parseTomlNode("""
title = "first"
title = "second"
""")

  test "JSON config parser rejects duplicate keys instead of overwriting":
    expect ValueError:
      discard parseConfigText("""{"mode":"first","mode":"second"}""", cfgJson)

  # {.testKind: tkBugfix.}
  test "TOML parser decodes \\u and \\U escapes to UTF-8":
    var doc: JsonNode = parseTomlNode("""
a = "caf\u00e9"
b = "\u0000\u00ff"
c = "\U0001F33F"
""")
    check doc["a"].getStr() == "café"
    check doc["b"].getStr() == "\x00\xC3\xBF"
    check doc["c"].getStr() == "🌿"

  # {.testKind: tkEdgeCase.}
  test "TOML parser refuses a broken \\u escape":
    expect ValueError:
      discard parseTomlNode("a = \"\\u00g1\"\n")
    expect ValueError:
      discard parseTomlNode("a = \"\\uD800\"\n")

  # {.testKind: tkRegression, covers: "parseTomlNode", pins: "unicode.strip raised IndexDefect on malformed UTF-8 (config files with random bytes)".}
  test "TOML parser never raises anything but ValueError on bytes that are not UTF-8":
    var
      bad: seq[string] = @["a = 1\n\xff\xfe\xc3\x28 = 2\n", "\xc3", "[\xe2\x82]\n", "x = \xf0\x9f\n\xc3\n",
        "\xff", "  \xc3  \n", "k = [\xff, \xfe]\n"]
    for s in bad:
      try:
        discard parseTomlNode(s)
      except ValueError:
        discard
