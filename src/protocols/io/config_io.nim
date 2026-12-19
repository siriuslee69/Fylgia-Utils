# ==================================================
# | Fylgia Utils - Config IO                       |
# |------------------------------------------------|
# | Parse/render JSON and TOML config root nodes.  |
# ==================================================

import std/[json, os, parsejson, sets, streams, strutils]
from std/unicode import Rune, toUTF8   # NOT `import unicode`: its `strip` raises IndexDefect on malformed UTF-8
import runePragmas

type
  ConfigFormat* = enum
    cfgJson,
    cfgToml

proc jsonPathChild(path, key: string): string {.role: helper.} =
  ## Build one dotted JSON path for duplicate-key diagnostics.
  if path.len == 0 or path == "$":
    result = "$." & key
  else:
    result = path & "." & key

proc assertNoDuplicateJsonKeys(rawData: string; sourcePath: string): void {.role: parser.} =
  ## Reject duplicate JSON object keys before std/json overwrites them.
  var
    parser: JsonParser = default(JsonParser)
  open(parser, newStringStream(rawData), sourcePath)
  defer:
    close(parser)

  proc fail(msg: string): void {.role: helper, noreturn.} =
    raise newException(JsonParsingError, msg)

  proc failParser(): void {.role: helper, noreturn.} =
    raise newException(JsonParsingError, errorMsg(parser))

  proc walkValue(path: string): void {.role: parser.}

  proc walkObject(path: string): void {.role: parser.} =
    var
      seen: HashSet[string] = initHashSet[string]()
      key: string = ""
      childPath: string = ""
    next(parser)
    while true:
      case kind(parser)
      of jsonObjectEnd:
        next(parser)
        return
      of jsonString:
        key = str(parser)
        childPath = jsonPathChild(path, key)
        if seen.contains(key):
          fail("duplicate JSON key: " & childPath)
        seen.incl(key)
        next(parser)
        walkValue(childPath)
      of jsonError:
        failParser()
      of jsonEof:
        fail("unexpected EOF while parsing JSON object")
      else:
        fail("invalid JSON object state near " & path)

  proc walkArray(path: string): void {.role: parser.} =
    var
      i: int = 0
    next(parser)
    while true:
      case kind(parser)
      of jsonArrayEnd:
        next(parser)
        return
      of jsonError:
        failParser()
      of jsonEof:
        fail("unexpected EOF while parsing JSON array")
      else:
        walkValue(path & "[" & $i & "]")
        i = i + 1

  proc walkValue(path: string): void {.role: parser.} =
    case kind(parser)
    of jsonObjectStart:
      walkObject(path)
    of jsonArrayStart:
      walkArray(path)
    of jsonString, jsonInt, jsonFloat, jsonTrue, jsonFalse, jsonNull:
      next(parser)
    of jsonError:
      failParser()
    of jsonEof:
      fail("unexpected EOF while parsing JSON value")
    else:
      fail("invalid JSON value state near " & path)

  next(parser)
  walkValue("$")
  if kind(parser) == jsonError:
    failParser()
  if kind(parser) != jsonEof:
    fail("unexpected trailing JSON content")

proc detectConfigFormat*(p: string): ConfigFormat {.role: parser.} =
  ## p: config file path used to infer the format.
  var
    ext: string = splitFile(p).ext.toLowerAscii()
  if ext == ".toml":
    result = cfgToml
  else:
    result = cfgJson

proc quoteTomlString(v: string): string {.role: helper.} =
  var
    t: string = v
  t = t.replace("\\", "\\\\")
  t = t.replace("\"", "\\\"")
  t = t.replace("\b", "\\b")
  t = t.replace("\f", "\\f")
  t = t.replace("\n", "\\n")
  t = t.replace("\r", "\\r")
  t = t.replace("\t", "\\t")
  result = "\"" & t & "\""

proc isBareTomlKeyPart(v: string): bool {.role: parser.} =
  var
    i: int = 0
    ch: char = '\0'
  result = false
  if v.len == 0:
    return
  i = 0
  while i < v.len:
    ch = v[i]
    if not ((ch >= 'a' and ch <= 'z') or (ch >= 'A' and ch <= 'Z') or
        (ch >= '0' and ch <= '9') or ch == '-' or ch == '_'):
      result = false
      return
    i = i + 1
  result = true

proc formatTomlKeyPart(v: string): string {.role: helper.} =
  if isBareTomlKeyPart(v):
    result = v
  else:
    result = quoteTomlString(v)

proc formatTomlPath(parts: seq[string]): string {.role: helper.} =
  var
    i: int = 0
    outParts: seq[string] = @[]
  i = 0
  while i < parts.len:
    outParts.add(formatTomlKeyPart(parts[i]))
    i = i + 1
  result = outParts.join(".")

proc stripTomlComment(line: string): string {.role: sanitizer.} =
  var
    i: int = 0
    inDouble: bool = false
    inSingle: bool = false
    escapeNext: bool = false
  i = 0
  result = line
  while i < line.len:
    if escapeNext:
      escapeNext = false
      i = i + 1
      continue
    if inDouble:
      if line[i] == '\\':
        escapeNext = true
      elif line[i] == '"':
        inDouble = false
      i = i + 1
      continue
    if inSingle:
      if line[i] == '\'':
        inSingle = false
      i = i + 1
      continue
    if line[i] == '"':
      inDouble = true
    elif line[i] == '\'':
      inSingle = true
    elif line[i] == '#':
      result = line[0 ..< i]
      return
    i = i + 1

proc splitDottedTomlPath(raw: string): seq[string] {.role: parser.} =
  var
    i: int = 0
    start: int = 0
    inDouble: bool = false
    inSingle: bool = false
    escapeNext: bool = false
    part: string = ""
    t: string = raw.strip()
  if t.len == 0:
    raise newException(ValueError, "empty TOML dotted path")
  i = 0
  while i <= t.len:
    if i == t.len or (t[i] == '.' and not inDouble and not inSingle):
      part = t[start ..< i].strip()
      if part.len == 0:
        raise newException(ValueError, "empty TOML dotted path segment")
      if part.len >= 2 and ((part[0] == '"' and part[^1] == '"') or
          (part[0] == '\'' and part[^1] == '\'')):
        part = part[1 .. ^2]
      result.add(part)
      start = i + 1
      i = i + 1
      continue
    if escapeNext:
      escapeNext = false
      i = i + 1
      continue
    if inDouble:
      if t[i] == '\\':
        escapeNext = true
      elif t[i] == '"':
        inDouble = false
      i = i + 1
      continue
    if inSingle:
      if t[i] == '\'':
        inSingle = false
      i = i + 1
      continue
    if t[i] == '"':
      inDouble = true
    elif t[i] == '\'':
      inSingle = true
    i = i + 1
  if inDouble or inSingle or escapeNext:
    raise newException(ValueError, "unterminated TOML dotted path")

proc lastArrayObject(n: JsonNode): JsonNode {.role: helper.} =
  if n.kind != JArray:
    raise newException(ValueError, "expected array while resolving TOML table")
  if n.len == 0 or n[n.len - 1].kind != JObject:
    n.add(newJObject())
  result = n[n.len - 1]

proc ensureTomlTable(root: JsonNode; parts: seq[string];
    arrayTable: bool): JsonNode {.role: truthBuilder.} =
  var
    cur: JsonNode = root
    i: int = 0
    key: string = ""
  if root.kind != JObject:
    raise newException(ValueError, "TOML root must be an object")
  if parts.len == 0:
    result = root
    return
  i = 0
  while i < parts.len:
    key = parts[i]
    if cur.kind != JObject:
      raise newException(ValueError, "invalid TOML table path: " & parts.join("."))
    if i == parts.len - 1 and arrayTable:
      if not cur.hasKey(key):
        cur[key] = newJArray()
      elif cur[key].kind != JArray:
        raise newException(ValueError, "TOML table path conflicts with non-array table: " & parts.join("."))
      cur[key].add(newJObject())
      result = cur[key][cur[key].len - 1]
      return
    if not cur.hasKey(key):
      cur[key] = newJObject()
    elif cur[key].kind == JArray:
      cur = lastArrayObject(cur[key])
      i = i + 1
      continue
    elif cur[key].kind != JObject:
      raise newException(ValueError, "TOML table path conflicts with scalar value: " & parts.join("."))
    cur = cur[key]
    i = i + 1
  result = cur

proc assignTomlValue(cur: JsonNode; parts: seq[string]; value: JsonNode): void {.role: truthBuilder.} =
  var
    node: JsonNode = cur
    i: int = 0
    key: string = ""
  if parts.len == 0:
    raise newException(ValueError, "empty TOML key path")
  i = 0
  while i < parts.len - 1:
    key = parts[i]
    if node.kind != JObject:
      raise newException(ValueError, "invalid TOML key path: " & parts.join("."))
    if not node.hasKey(key):
      node[key] = newJObject()
    elif node[key].kind == JArray:
      node = lastArrayObject(node[key])
      i = i + 1
      continue
    elif node[key].kind != JObject:
      raise newException(ValueError, "TOML key path conflicts with scalar value: " & parts.join("."))
    node = node[key]
    i = i + 1
  if node.kind != JObject:
    raise newException(ValueError, "invalid TOML assignment target")
  if node.hasKey(parts[^1]):
    raise newException(ValueError, "duplicate TOML key path: " & parts.join("."))
  node[parts[^1]] = value

proc skipTomlWhitespace(raw: string; pos: var int): void {.role: helper.} =
  while pos < raw.len and raw[pos] in {' ', '\t', '\r', '\n'}:
    pos = pos + 1

proc parseTomlUnicodeEscape(raw: string; pos: var int; digits: int): string {.role: parser.} =
  ## raw/pos: `pos` sits on the `u` or `U` of `\uXXXX` / `\UXXXXXXXX`.
  ## digits: 4 or 8. Returns the code point as UTF-8 and leaves `pos` on
  ## the last hex digit, the way a one-letter escape leaves it on its letter.
  ##
  ##   "é"  ->  "é"   (two bytes: C3 A9)
  var
    code: int = 0
  if pos + digits >= raw.len:
    raise newException(ValueError, "TOML \\u escape needs " & $digits & " hex digits")
  try:
    code = parseHexInt(raw[pos + 1 .. pos + digits])
  except ValueError:
    raise newException(ValueError, "TOML \\u escape is not hex: " & raw[pos + 1 .. pos + digits])
  if code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF):
    raise newException(ValueError, "TOML \\u escape is not a Unicode scalar value")
  pos = pos + digits
  result = toUTF8(Rune(code))

proc parseTomlStringLiteral(raw: string; pos: var int): string {.role: parser.} =
  var
    quote: char = '\0'
    ch: char = '\0'
  if pos >= raw.len or (raw[pos] != '"' and raw[pos] != '\''):
    raise newException(ValueError, "expected TOML string")
  quote = raw[pos]
  pos = pos + 1
  while pos < raw.len:
    ch = raw[pos]
    if quote == '"' and ch == '\\':
      pos = pos + 1
      if pos >= raw.len:
        raise newException(ValueError, "unterminated TOML escape sequence")
      case raw[pos]
      of '"':
        result.add('"')
      of '\\':
        result.add('\\')
      of 'b':
        result.add('\b')
      of 'f':
        result.add('\f')
      of 'n':
        result.add('\n')
      of 'r':
        result.add('\r')
      of 't':
        result.add('\t')
      of 'e':
        result.add('\e')
      of 'u':
        result.add(parseTomlUnicodeEscape(raw, pos, 4))
      of 'U':
        result.add(parseTomlUnicodeEscape(raw, pos, 8))
      else:
        result.add(raw[pos])
      pos = pos + 1
      continue
    if ch == quote:
      pos = pos + 1
      return
    result.add(ch)
    pos = pos + 1
  raise newException(ValueError, "unterminated TOML string")

proc parseTomlValueRaw(raw: string; pos: var int): JsonNode {.role: parser.}

proc parseTomlArray(raw: string; pos: var int): JsonNode {.role: parser.} =
  var
    value: JsonNode = nil
  if pos >= raw.len or raw[pos] != '[':
    raise newException(ValueError, "expected TOML array")
  result = newJArray()
  pos = pos + 1
  skipTomlWhitespace(raw, pos)
  if pos < raw.len and raw[pos] == ']':
    pos = pos + 1
    return
  while pos < raw.len:
    value = parseTomlValueRaw(raw, pos)
    result.add(value)
    skipTomlWhitespace(raw, pos)
    if pos >= raw.len:
      break
    if raw[pos] == ',':
      pos = pos + 1
      skipTomlWhitespace(raw, pos)
      continue
    if raw[pos] == ']':
      pos = pos + 1
      return
    raise newException(ValueError, "invalid TOML array separator")
  raise newException(ValueError, "unterminated TOML array")

proc parseTomlScalar(raw: string; pos: var int): JsonNode {.role: parser.} =
  var
    start: int = pos
    token: string = ""
    i64: BiggestInt = 0
    f64: float = 0.0
  while pos < raw.len and raw[pos] notin {' ', '\t', '\r', '\n', ',', ']'}:
    pos = pos + 1
  token = raw[start ..< pos].strip()
  if token.len == 0:
    raise newException(ValueError, "empty TOML value")
  if token == "true":
    result = newJBool(true)
    return
  if token == "false":
    result = newJBool(false)
    return
  try:
    i64 = parseBiggestInt(token)
    result = newJInt(i64)
    return
  except ValueError:
    discard
  try:
    f64 = parseFloat(token)
    result = newJFloat(f64)
    return
  except ValueError:
    discard
  raise newException(ValueError, "unsupported TOML scalar: " & token)

proc parseTomlValueRaw(raw: string; pos: var int): JsonNode {.role: parser.} =
  skipTomlWhitespace(raw, pos)
  if pos >= raw.len:
    raise newException(ValueError, "missing TOML value")
  if raw[pos] == '"' or raw[pos] == '\'':
    result = newJString(parseTomlStringLiteral(raw, pos))
  elif raw[pos] == '[':
    result = parseTomlArray(raw, pos)
  else:
    result = parseTomlScalar(raw, pos)

proc parseTomlValue(raw: string): JsonNode {.role: parser.} =
  var
    pos: int = 0
  result = parseTomlValueRaw(raw, pos)
  skipTomlWhitespace(raw, pos)
  if pos < raw.len:
    raise newException(ValueError, "unexpected trailing TOML value content")

proc splitTomlKeyValue(raw: string): tuple[ok: bool, key: string, value: string] {.role: parser.} =
  var
    i: int = 0
    inDouble: bool = false
    inSingle: bool = false
    escapeNext: bool = false
    line: string = stripTomlComment(raw).strip()
  if line.len == 0:
    result = (false, "", "")
    return
  i = 0
  while i < line.len:
    if escapeNext:
      escapeNext = false
      i = i + 1
      continue
    if inDouble:
      if line[i] == '\\':
        escapeNext = true
      elif line[i] == '"':
        inDouble = false
      i = i + 1
      continue
    if inSingle:
      if line[i] == '\'':
        inSingle = false
      i = i + 1
      continue
    if line[i] == '"':
      inDouble = true
    elif line[i] == '\'':
      inSingle = true
    elif line[i] == '=':
      result = (true, line[0 ..< i].strip(), line[i + 1 .. ^1].strip())
      return
    i = i + 1
  if inDouble or inSingle or escapeNext:
    raise newException(ValueError, "unterminated TOML key/value line")
  result = (false, "", "")

proc parseTomlNode*(raw: string): JsonNode {.role: parser.} =
  var
    root: JsonNode = newJObject()
    cur: JsonNode = root
    lines: seq[string] = raw.splitLines()
    i: int = 0
    line: string = ""
    body: string = ""
    parts: seq[string] = @[]
    kv: tuple[ok: bool, key: string, value: string] = (false, "", "")
  i = 0
  while i < lines.len:
    line = stripTomlComment(lines[i]).strip()
    if line.len == 0:
      i = i + 1
      continue
    if line.startsWith("[[") and line.endsWith("]]"):
      body = line[2 .. ^3].strip()
      parts = splitDottedTomlPath(body)
      cur = ensureTomlTable(root, parts, true)
      i = i + 1
      continue
    if line.startsWith("[") and line.endsWith("]"):
      body = line[1 .. ^2].strip()
      parts = splitDottedTomlPath(body)
      cur = ensureTomlTable(root, parts, false)
      i = i + 1
      continue
    kv = splitTomlKeyValue(lines[i])
    if not kv.ok:
      raise newException(ValueError, "invalid TOML line: " & lines[i])
    parts = splitDottedTomlPath(kv.key)
    assignTomlValue(cur, parts, parseTomlValue(kv.value))
    i = i + 1
  result = root

proc isTomlArrayOfTables(n: JsonNode): bool {.role: parser.} =
  var
    i: int = 0
  result = false
  if n.kind != JArray or n.len == 0:
    return
  i = 0
  while i < n.len:
    if n[i].kind != JObject:
      result = false
      return
    i = i + 1
  result = true

proc renderTomlValue(n: JsonNode): string {.role: helper.} =
  var
    i: int = 0
    parts: seq[string] = @[]
  case n.kind
  of JString:
    result = quoteTomlString(n.getStr())
  of JInt:
    result = $n.getBiggestInt()
  of JFloat:
    result = $n.getFloat()
  of JBool:
    if n.getBool():
      result = "true"
    else:
      result = "false"
  of JArray:
    if isTomlArrayOfTables(n):
      raise newException(ValueError, "array-of-table values must be rendered as TOML sections")
    i = 0
    while i < n.len:
      parts.add(renderTomlValue(n[i]))
      i = i + 1
    result = "[" & parts.join(", ") & "]"
  of JObject:
    raise newException(ValueError, "object values must be rendered as TOML tables")
  of JNull:
    raise newException(ValueError, "null values are not supported in TOML config output")

proc emitTomlObject(path: seq[string]; node: JsonNode; lines: var seq[string];
    emitHeader: bool): void {.role: helper.}

proc appendBlankLine(lines: var seq[string]): void {.role: helper.} =
  if lines.len > 0 and lines[^1].len > 0:
    lines.add("")

proc emitTomlArrayTable(path: seq[string]; node: JsonNode; lines: var seq[string]): void {.role: helper.} =
  var
    i: int = 0
  i = 0
  while i < node.len:
    appendBlankLine(lines)
    lines.add("[[" & formatTomlPath(path) & "]]")
    emitTomlObject(path, node[i], lines, false)
    i = i + 1

proc emitTomlObject(path: seq[string]; node: JsonNode; lines: var seq[string];
    emitHeader: bool): void {.role: helper.} =
  var
    scalarKeys: seq[string] = @[]
    objectKeys: seq[string] = @[]
    arrayTableKeys: seq[string] = @[]
  if node.kind != JObject:
    raise newException(ValueError, "TOML output root must be a JSON object")
  if emitHeader:
    appendBlankLine(lines)
    lines.add("[" & formatTomlPath(path) & "]")
  for key, value in node:
    if value.kind == JObject:
      objectKeys.add(key)
    elif isTomlArrayOfTables(value):
      arrayTableKeys.add(key)
    else:
      scalarKeys.add(key)
  for key in scalarKeys:
    lines.add(formatTomlKeyPart(key) & " = " & renderTomlValue(node[key]))
  for key in objectKeys:
    emitTomlObject(path & @[key], node[key], lines, true)
  for key in arrayTableKeys:
    emitTomlArrayTable(path & @[key], node[key], lines)

proc renderTomlNode*(node: JsonNode): string {.role: helper.} =
  var
    lines: seq[string] = @[]
  emitTomlObject(@[], node, lines, false)
  if lines.len == 0:
    result = ""
    return
  result = lines.join("\n") & "\n"

proc parseConfigText*(raw: string; format: ConfigFormat): JsonNode {.role: orchestrator.} =
  case format
  of cfgJson:
    assertNoDuplicateJsonKeys(raw, "config JSON")
    result = parseJson(raw)
  of cfgToml:
    result = parseTomlNode(raw)

proc parseConfigText*(raw: string; p: string): JsonNode {.role: orchestrator.} =
  result = parseConfigText(raw, detectConfigFormat(p))

proc renderConfigText*(node: JsonNode; format: ConfigFormat): string {.role: orchestrator.} =
  case format
  of cfgJson:
    result = $node
  of cfgToml:
    result = renderTomlNode(node)

proc renderConfigText*(node: JsonNode; p: string): string {.role: orchestrator.} =
  result = renderConfigText(node, detectConfigFormat(p))

proc readConfigNode*(p: string): JsonNode {.role: dataFetcher.} =
  result = parseConfigText(readFile(p), p)

proc writeConfigNode*(p: string; node: JsonNode): void {.role: dataWriter.} =
  writeFile(p, renderConfigText(node, p))
