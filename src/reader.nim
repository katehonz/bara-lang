# Clojure Reader (EDN subset)
import strutils, sequtils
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
  c in Letters or c in Digits or c in {'+', '-', '*', '/', '_', '?', '!', '=', '<', '>', '.', '\'', '#', '%', '&'}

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
    if i + 1 < s.len and s[i+1] in Digits:
      inc i
      while i < s.len and s[i] in Digits:
        inc i
      if i < s.len and s[i] == '.':
        inc i
        while i < s.len and s[i] in Digits:
          inc i
      return s[start..<i]
    else:
      # it's a symbol like - or +
      inc i
      while i < s.len and isSymChar(s[i]):
        inc i
      return s[start..<i]
  elif s[i] in Digits:
    while i < s.len and s[i] in Digits:
      inc i
    if i < s.len and s[i] == '.':
      inc i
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
  for j in startIdx..<tok.len:
    if tok[j] == '.':
      if isFloat:
        isNumber = false
        break
      isFloat = true
    elif tok[j] notin Digits:
      isNumber = false
      break
  
  if isNumber and tok.len > startIdx:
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
    items.add(readForm(s, i))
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
    items.add(readForm(s, i))
  return cljVector(items)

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
  of '"':
    return cljString(readStringTok(s, i))
  of '\'':
    inc i  # skip quote
    let form = readForm(s, i)
    return cljList(@[cljSymbol("quote"), form])
  else:
    return readAtom(s, i)

proc readOne*(s: string, i: var int): CljVal =
  skipWhitespaceAndComments(s, i)
  if i >= s.len:
    return nil
  return readForm(s, i)

proc read*(s: string): CljVal =
  var i = 0
  let result = readForm(s, i)
  skipWhitespaceAndComments(s, i)
  if i < s.len:
    raise newException(ReaderError, "Extra input after form: " & s[i..^1])
  return result

proc readAll*(s: string): seq[CljVal] =
  var i = 0
  var forms: seq[CljVal] = @[]
  while true:
    skipWhitespaceAndComments(s, i)
    if i >= s.len:
      break
    forms.add(readForm(s, i))
  return forms
