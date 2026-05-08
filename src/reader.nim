# Clojure Reader (EDN subset)
import strutils
import types

type
  ReaderError* = object of CatchableError

proc skipWhitespaceAndComments(s: string, i: var int) =
  while i < s.len:
    let c = s[i]
    if c in Whitespace:
      inc i
    elif c == ';':
      while i < s.len and s[i] != '\n':
        inc i
    else:
      break

proc isSymChar(c: char): bool =
  c in Letters or c in Digits or c in {'+', '-', '*', '/', '_', '?', '!', '=', '<', '>', '.', '\'', '#', '%', '&', ':'}

proc readStringTok(s: string, i: var int): string =
  inc i  # skip opening quote
  var resultStr = ""
  while i < s.len and s[i] != '"':
    if s[i] == '\\' and i + 1 < s.len:
      inc i
      case s[i]
      of 'n': resultStr.add('\n')
      of 't': resultStr.add('\t')
      of 'r': resultStr.add('\r')
      of '\\': resultStr.add('\\')
      of '"': resultStr.add('"')
      else: resultStr.add(s[i])
    else:
      resultStr.add(s[i])
    inc i
  if i >= s.len:
    raise newException(ReaderError, "Unterminated string")
  inc i  # skip closing quote
  return resultStr

proc readNumberOrSym(s: string, i: var int): string =
  var start = i
  # handle negative sign or standalone operators
  if s[i] == '-' or s[i] == '+':
    # Check for negative float without leading zero: -.5
    if i + 2 < s.len and s[i+1] == '.' and s[i+2] in Digits:
      inc i  # skip sign
      inc i  # skip dot
      while i < s.len and s[i] in Digits:
        inc i
      # Handle scientific notation: -.5e-3
      if i < s.len and (s[i] == 'e' or s[i] == 'E'):
        inc i
        if i < s.len and (s[i] == '-' or s[i] == '+'):
          inc i
        if i < s.len and s[i] in Digits:
          while i < s.len and s[i] in Digits:
            inc i
      return s[start..<i]
    elif i + 1 < s.len and s[i+1] in Digits:
      inc i
      while i < s.len and s[i] in Digits:
        inc i
      if i < s.len and s[i] == '.':
        inc i
        while i < s.len and s[i] in Digits:
          inc i
      # Handle scientific notation: 1e5, -1.5e-3
      if i < s.len and (s[i] == 'e' or s[i] == 'E'):
        inc i
        if i < s.len and (s[i] == '-' or s[i] == '+'):
          inc i
        if i < s.len and s[i] in Digits:
          while i < s.len and s[i] in Digits:
            inc i
      return s[start..<i]
    else:
      # it's a symbol like - or +
      inc i
      while i < s.len and isSymChar(s[i]):
        inc i
      return s[start..<i]
  elif s[i] in Digits or (s[i] == '.' and i + 1 < s.len and s[i+1] in Digits):
    if s[i] == '.':
      inc i  # skip leading dot
    while i < s.len and s[i] in Digits:
      inc i
    if i < s.len and s[i] == '.':
      inc i
      while i < s.len and s[i] in Digits:
        inc i
    if i < s.len and (s[i] == 'e' or s[i] == 'E'):
      inc i
      if i < s.len and (s[i] == '-' or s[i] == '+'):
        inc i
      if i < s.len and s[i] in Digits:
        while i < s.len and s[i] in Digits:
          inc i
    return s[start..<i]
  else:
    while i < s.len and isSymChar(s[i]):
      inc i
    return s[start..<i]

proc readAtom(s: string, i: var int): CljVal =
  let tok = readNumberOrSym(s, i)
  if tok.len == 0:
    raise newException(ReaderError, "Empty token at position " & $i)
  
  # nil, true, false
  if tok == "nil": return cljNil()
  if tok == "true": return cljBool(true)
  if tok == "false": return cljBool(false)
  
  # keyword
  if tok[0] == ':':
    return cljKeyword(tok[1..^1])
  
  # number
  var isFloat = false
  var isNumber = true
  var startIdx = 0
  if tok[0] == '-' or tok[0] == '+':
    if tok.len == 1:
      isNumber = false
    else:
      startIdx = 1
  var sawExp = false
  for j in startIdx..<tok.len:
    if tok[j] == '.':
      if isFloat:
        isNumber = false
        break
      isFloat = true
    elif tok[j] == 'e' or tok[j] == 'E':
      if sawExp:
        isNumber = false
        break
      sawExp = true
      isFloat = true
      if j + 1 < tok.len and (tok[j+1] == '-' or tok[j+1] == '+'):
        discard  # skip exponent sign
    elif tok[j] notin Digits:
      if sawExp and (tok[j] == '-' or tok[j] == '+'):
        if j > 0 and (tok[j-1] == 'e' or tok[j-1] == 'E'):
          continue
      isNumber = false
      break
  
  if isNumber and tok.len > startIdx:
    var hasDigit = false
    for j in startIdx..<tok.len:
      if tok[j] in Digits:
        hasDigit = true
        break
    if hasDigit:
      if isFloat:
        return cljFloat(parseFloat(tok))
      else:
        return cljInt(parseInt(tok).int64)
  
  # symbol
  return cljSymbol(tok)

proc readForm(s: string, i: var int): CljVal

proc readList(s: string, i: var int): CljVal =
  inc i  # skip '('
  var items: seq[CljVal] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      raise newException(ReaderError, "Unterminated list")
    if s[i] == ')':
      inc i
      break
    let form = readForm(s, i)
    if form != nil:
      items.add(form)
  return cljList(items)

proc readVector(s: string, i: var int): CljVal =
  inc i  # skip '['
  var items: seq[CljVal] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      raise newException(ReaderError, "Unterminated vector")
    if s[i] == ']':
      inc i
      break
    let form = readForm(s, i)
    if form != nil:
      items.add(form)
  return cljVector(items)

proc readMap(s: string, i: var int): CljVal =
  inc i  # skip '{'
  var pairs: seq[(CljVal, CljVal)] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      raise newException(ReaderError, "Unterminated map")
    if s[i] == '}':
      inc i
      break
    let key = readForm(s, i)
    if key == nil:
      continue
    skipWhitespaceAndComments(s, i)
    if i >= s.len or s[i] == '}':
      raise newException(ReaderError, "Map must have even number of forms")
    let val = readForm(s, i)
    if val == nil:
      raise newException(ReaderError, "Map value cannot be nil")
    pairs.add((key, val))
  return cljMapFromPairs(pairs)

proc readSet(s: string, i: var int): CljVal =
  inc i  # skip '{' after # 
  var items: seq[CljVal] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      raise newException(ReaderError, "Unterminated set")
    if s[i] == '}':
      inc i
      break
    let form = readForm(s, i)
    if form != nil:
      items.add(form)
  return cljList(@[cljSymbol("set"), cljVector(items)])

proc readDispatch(s: string, i: var int): CljVal =
  inc i  # skip '#'
  if i >= s.len:
    raise newException(ReaderError, "Unexpected end after #")
  let c = s[i]
  case c
  of '{':
    return readSet(s, i)
  of '(':
    let fnBody = readList(s, i)
    return cljList(@[cljSymbol("fn*"), cljVector(@[cljSymbol("%")]), fnBody])
  of '\'':
    inc i
    let sym = readForm(s, i)
    return cljList(@[cljSymbol("var"), sym])
  of '_':
    inc i
    discard readForm(s, i)
    return nil
  else:
    raise newException(ReaderError, "Unknown dispatch macro: #" & c)

proc readWithMeta(s: string, i: var int): CljVal =
  inc i  # skip '^'
  let meta = readForm(s, i)
  let form = readForm(s, i)
  return cljList(@[cljSymbol("with-meta"), form, meta])

proc readSyntaxQuote(s: string, i: var int): CljVal =
  inc i  # skip '`'
  let form = readForm(s, i)
  return cljList(@[cljSymbol("syntax-quote"), form])

proc readUnquoteSplicing(s: string, i: var int): CljVal =
  inc i  # skip '~'
  inc i  # skip '@'
  let form = readForm(s, i)
  return cljList(@[cljSymbol("unquote-splicing"), form])

proc readUnquote(s: string, i: var int): CljVal =
  inc i  # skip '~'
  let form = readForm(s, i)
  return cljList(@[cljSymbol("unquote"), form])

proc readDeref(s: string, i: var int): CljVal =
  inc i  # skip '@'
  let form = readForm(s, i)
  return cljList(@[cljSymbol("deref"), form])

proc readForm(s: string, i: var int): CljVal =
  skipWhitespaceAndComments(s, i)
  if i >= s.len:
    raise newException(ReaderError, "Unexpected end of input")
  
  let c = s[i]
  case c
  of '(':
    return readList(s, i)
  of '[':
    return readVector(s, i)
  of '{':
    return readMap(s, i)
  of '"':
    return cljString(readStringTok(s, i))
  of '\'':
    inc i  # skip quote
    let form = readForm(s, i)
    return cljList(@[cljSymbol("quote"), form])
  of '#':
    return readDispatch(s, i)
  of '^':
    return readWithMeta(s, i)
  of '`':
    return readSyntaxQuote(s, i)
  of '~':
    if i + 1 < s.len and s[i+1] == '@':
      return readUnquoteSplicing(s, i)
    return readUnquote(s, i)
  of '@':
    return readDeref(s, i)
  else:
    return readAtom(s, i)

proc readOne*(s: string, i: var int): CljVal =
  skipWhitespaceAndComments(s, i)
  if i >= s.len:
    return nil
  result = readForm(s, i)
  while result == nil:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      return nil
    result = readForm(s, i)

proc read*(s: string): CljVal =
  var i = 0
  var res: CljVal = nil
  while res == nil:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      raise newException(ReaderError, "No form found")
    res = readForm(s, i)
  skipWhitespaceAndComments(s, i)
  if i < s.len:
    raise newException(ReaderError, "Extra input after form: " & s[i..^1])
  return res

proc readAll*(s: string): seq[CljVal] =
  var i = 0
  var forms: seq[CljVal] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      break
    let form = readForm(s, i)
    if form != nil:
      forms.add(form)
  return forms
