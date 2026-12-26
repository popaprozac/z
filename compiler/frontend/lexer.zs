import { TextBuffer } from "std/text";

export enum TokenKind {
  identifier,
  number,
  string,
  // Text that is no token; its message is the token's text.
  invalid,
  rawBody,
  templateStart,
  templateText,
  templateExpressionStart,
  templateExpressionEnd,
  templateEnd,
  importKeyword,
  exportKeyword,
  internalKeyword,
  fromKeyword,
  asKeyword,
  functionKeyword,
  asyncKeyword,
  awaitKeyword,
  scopeKeyword,
  structKeyword,
  classKeyword,
  traitKeyword,
  implementsKeyword,
  instanceofKeyword,
  enumKeyword,
  deinitKeyword,
  matchKeyword,
  ifKeyword,
  elseKeyword,
  whileKeyword,
  forKeyword,
  ofKeyword,
  breakKeyword,
  continueKeyword,
  trueKeyword,
  falseKeyword,
  nullKeyword,
  newKeyword,
  constructorKeyword,
  publicKeyword,
  privateKeyword,
  readonlyKeyword,
  staticKeyword,
  constKeyword,
  letKeyword,
  returnKeyword,
  throwsKeyword,
  throwKeyword,
  selectKeyword,
  yieldKeyword,
  attemptKeyword,
  tryKeyword,
  unsafeKeyword,
  weakKeyword,
  inKeyword,
  outKeyword,
  inoutKeyword,
  comptimeKeyword,
  leftParen,
  rightParen,
  leftBrace,
  rightBrace,
  leftBracket,
  rightBracket,
  colon,
  question,
  questionQuestion,
  comma,
  semicolon,
  dot,
  ellipsis,
  equal,
  equalEqual,
  bang,
  bangEqual,
  less,
  lessEqual,
  greater,
  greaterEqual,
  andAnd,
  orOr,
  bitAnd,
  bitOr,
  bitXor,
  shiftLeft,
  shiftRight,
  tilde,
  at,
  fatArrow,
  plus,
  minus,
  star,
  slash,
  percent,
  eof,
}

export struct Token {
  kind: TokenKind;
  text: String;
  offset: usize;
  line: usize;
  column: usize;
}

export struct LexerError {
  message: String;
  offset: usize;
  line: usize;
  column: usize;
}

// After `@raw(c)`, the body is the first `{` after the function's signature.
enum RawHeaderState {
  none,
  attributeName,
  attributeOpen,
  attributeLanguage,
  attributeClose,
  signature,
}

// The raw-header state after a punctuation token other than a raw body's `{`.
function rawHeaderAfterSymbol(state: RawHeaderState, kind: TokenKind): RawHeaderState {
  if (state == RawHeaderState.none) {
    if (kind == TokenKind.at) return RawHeaderState.attributeName;
    return state;
  }
  if (state == RawHeaderState.attributeOpen && kind == TokenKind.leftParen) return RawHeaderState.attributeLanguage;
  if (state == RawHeaderState.attributeClose && kind == TokenKind.rightParen) return RawHeaderState.signature;
  if (state == RawHeaderState.signature) {
    if (kind == TokenKind.semicolon) return RawHeaderState.none;
    return state;
  }
  return RawHeaderState.none;
}

function isIdentifierStart(byte: u8): boolean {
  return (byte >= 65 && byte <= 90)
    || (byte >= 97 && byte <= 122)
    || byte == 95;
}

function isIdentifierContinue(byte: u8): boolean {
  return isIdentifierStart(byte) || (byte >= 48 && byte <= 57);
}

function isDigit(byte: u8): boolean {
  return byte >= 48 && byte <= 57;
}

function isRadixDigit(byte: u8, radix: u8): boolean {
  if (radix == 2) return byte == 48 || byte == 49;
  return isDigit(byte) || (radix == 16 && ((byte >= 65 && byte <= 70) || (byte >= 97 && byte <= 102)));
}

// Whether each separator is between two digits.
function scanNumberDigits(in source: String, inout offset: usize, inout column: usize, radix: u8): boolean {
  // Numeric spellings contain only ASCII; byte and source columns advance alike.
  while (offset < source.byteLength && isRadixDigit(source.byteAt(offset), radix)) {
    offset = offset + 1;
    column = column + 1;
    if (offset < source.byteLength && source.byteAt(offset) == 95) {
      offset = offset + 1;
      column = column + 1;
      if (offset >= source.byteLength || !isRadixDigit(source.byteAt(offset), radix)) return false;
    }
  }
  return true;
}

const SEPARATOR_ERROR: String = "a numeric separator must occur between digits";

// Scans the number at `offset`: what is wrong with it, or "".
function scanNumber(in source: String, inout offset: usize, inout column: usize): String {
  if (source.byteAt(offset) == 48 && offset + 1 < source.byteLength) {
    const prefix = source.byteAt(offset + 1);
    if (prefix == 120 || prefix == 88 || prefix == 98 || prefix == 66) {
      let radix: u8 = 2;
      let label = "binary";
      if (prefix == 120 || prefix == 88) {
        radix = 16;
        label = "hexadecimal";
      }
      offset = offset + 2;
      column = column + 2;
      if (offset >= source.byteLength || !isRadixDigit(source.byteAt(offset), radix)) {
        return `a ${label} literal requires at least one digit`;
      }
      if (!scanNumberDigits(source, inout offset, inout column, radix)) return copy SEPARATOR_ERROR;
      if (offset < source.byteLength && isIdentifierContinue(source.byteAt(offset))) {
        return `invalid digit in a ${label} literal`;
      }
      return "";
    }
  }
  if (!scanNumberDigits(source, inout offset, inout column, 10)) return copy SEPARATOR_ERROR;
  if (offset + 1 < source.byteLength && source.byteAt(offset) == 46 && isDigit(source.byteAt(offset + 1))) {
    offset = offset + 1;
    column = column + 1;
    if (!scanNumberDigits(source, inout offset, inout column, 10)) return copy SEPARATOR_ERROR;
  }
  if (offset < source.byteLength && (source.byteAt(offset) == 101 || source.byteAt(offset) == 69)) {
    offset = offset + 1;
    column = column + 1;
    if (offset < source.byteLength && (source.byteAt(offset) == 43 || source.byteAt(offset) == 45)) {
      offset = offset + 1;
      column = column + 1;
    }
    if (offset >= source.byteLength || !isDigit(source.byteAt(offset))) {
      return "a numeric exponent requires at least one digit";
    }
    if (!scanNumberDigits(source, inout offset, inout column, 10)) return copy SEPARATOR_ERROR;
  }
  return "";
}

function isWhitespace(byte: u8): boolean {
  return byte == 9 || byte == 10 || byte == 11 || byte == 12 || byte == 13 || byte == 32;
}

export function keywordKind(in text: String): Option<TokenKind> {
  if (text == "import") return Option.some(TokenKind.importKeyword);
  if (text == "export") return Option.some(TokenKind.exportKeyword);
  if (text == "internal") return Option.some(TokenKind.internalKeyword);
  if (text == "from") return Option.some(TokenKind.fromKeyword);
  if (text == "as") return Option.some(TokenKind.asKeyword);
  if (text == "function") return Option.some(TokenKind.functionKeyword);
  if (text == "async") return Option.some(TokenKind.asyncKeyword);
  if (text == "await") return Option.some(TokenKind.awaitKeyword);
  if (text == "scope") return Option.some(TokenKind.scopeKeyword);
  if (text == "struct") return Option.some(TokenKind.structKeyword);
  if (text == "class") return Option.some(TokenKind.classKeyword);
  if (text == "trait") return Option.some(TokenKind.traitKeyword);
  if (text == "implements") return Option.some(TokenKind.implementsKeyword);
  if (text == "instanceof") return Option.some(TokenKind.instanceofKeyword);
  if (text == "enum") return Option.some(TokenKind.enumKeyword);
  if (text == "deinit") return Option.some(TokenKind.deinitKeyword);
  if (text == "match") return Option.some(TokenKind.matchKeyword);
  if (text == "if") return Option.some(TokenKind.ifKeyword);
  if (text == "else") return Option.some(TokenKind.elseKeyword);
  if (text == "while") return Option.some(TokenKind.whileKeyword);
  if (text == "for") return Option.some(TokenKind.forKeyword);
  if (text == "of") return Option.some(TokenKind.ofKeyword);
  if (text == "break") return Option.some(TokenKind.breakKeyword);
  if (text == "continue") return Option.some(TokenKind.continueKeyword);
  if (text == "true") return Option.some(TokenKind.trueKeyword);
  if (text == "false") return Option.some(TokenKind.falseKeyword);
  if (text == "null") return Option.some(TokenKind.nullKeyword);
  if (text == "new") return Option.some(TokenKind.newKeyword);
  if (text == "constructor") return Option.some(TokenKind.constructorKeyword);
  if (text == "public") return Option.some(TokenKind.publicKeyword);
  if (text == "private") return Option.some(TokenKind.privateKeyword);
  if (text == "readonly") return Option.some(TokenKind.readonlyKeyword);
  if (text == "static") return Option.some(TokenKind.staticKeyword);
  if (text == "const") return Option.some(TokenKind.constKeyword);
  if (text == "let") return Option.some(TokenKind.letKeyword);
  if (text == "return") return Option.some(TokenKind.returnKeyword);
  if (text == "throws") return Option.some(TokenKind.throwsKeyword);
  if (text == "throw") return Option.some(TokenKind.throwKeyword);
  if (text == "select") return Option.some(TokenKind.selectKeyword);
  if (text == "yield") return Option.some(TokenKind.yieldKeyword);
  if (text == "attempt") return Option.some(TokenKind.attemptKeyword);
  if (text == "try") return Option.some(TokenKind.tryKeyword);
  if (text == "unsafe") return Option.some(TokenKind.unsafeKeyword);
  if (text == "weak") return Option.some(TokenKind.weakKeyword);
  if (text == "in") return Option.some(TokenKind.inKeyword);
  if (text == "out") return Option.some(TokenKind.outKeyword);
  if (text == "inout") return Option.some(TokenKind.inoutKeyword);
  if (text == "comptime") return Option.some(TokenKind.comptimeKeyword);
  return Option.none;
}

function pairedSymbolKind(first: u8, second: u8): Option<TokenKind> {
  if (first == 61 && second == 62) return Option.some(TokenKind.fatArrow);
  if (first == 61 && second == 61) return Option.some(TokenKind.equalEqual);
  if (first == 33 && second == 61) return Option.some(TokenKind.bangEqual);
  if (first == 60 && second == 61) return Option.some(TokenKind.lessEqual);
  if (first == 62 && second == 61) return Option.some(TokenKind.greaterEqual);
  if (first == 38 && second == 38) return Option.some(TokenKind.andAnd);
  if (first == 124 && second == 124) return Option.some(TokenKind.orOr);
  if (first == 63 && second == 63) return Option.some(TokenKind.questionQuestion);
  if (first == 60 && second == 60) return Option.some(TokenKind.shiftLeft);
  if (first == 62 && second == 62) return Option.some(TokenKind.shiftRight);
  return Option.none;
}

function singleSymbolKind(byte: u8): Option<TokenKind> {
  if (byte == 40) return Option.some(TokenKind.leftParen);
  if (byte == 41) return Option.some(TokenKind.rightParen);
  if (byte == 123) return Option.some(TokenKind.leftBrace);
  if (byte == 125) return Option.some(TokenKind.rightBrace);
  if (byte == 91) return Option.some(TokenKind.leftBracket);
  if (byte == 93) return Option.some(TokenKind.rightBracket);
  if (byte == 58) return Option.some(TokenKind.colon);
  if (byte == 63) return Option.some(TokenKind.question);
  if (byte == 44) return Option.some(TokenKind.comma);
  if (byte == 59) return Option.some(TokenKind.semicolon);
  if (byte == 46) return Option.some(TokenKind.dot);
  if (byte == 61) return Option.some(TokenKind.equal);
  if (byte == 33) return Option.some(TokenKind.bang);
  if (byte == 60) return Option.some(TokenKind.less);
  if (byte == 62) return Option.some(TokenKind.greater);
  if (byte == 43) return Option.some(TokenKind.plus);
  if (byte == 45) return Option.some(TokenKind.minus);
  if (byte == 42) return Option.some(TokenKind.star);
  if (byte == 47) return Option.some(TokenKind.slash);
  if (byte == 37) return Option.some(TokenKind.percent);
  if (byte == 38) return Option.some(TokenKind.bitAnd);
  if (byte == 124) return Option.some(TokenKind.bitOr);
  if (byte == 94) return Option.some(TokenKind.bitXor);
  if (byte == 126) return Option.some(TokenKind.tilde);
  if (byte == 64) return Option.some(TokenKind.at);
  return Option.none;
}

function pushToken(
  inout tokens: Array<Token>,
  kind: TokenKind,
  text: String,
  offset: usize,
  line: usize,
  column: usize
): void {
  tokens.push(Token({ kind, text, offset, line, column }));
}

// Records an error in the text at the token being read, and leaves a token that
// says so in place of it and of what was read of it since `kept` tokens.
function pushInvalid(
  inout tokens: Array<Token>,
  inout errors: Array<LexerError>,
  kept: usize,
  error: LexerError
): void {
  while (tokens.length > kept) { const unused = tokens.pop(); }
  tokens.push(Token({
    kind: TokenKind.invalid, text: copy error.message, offset: error.offset, line: error.line, column: error.column,
  }));
  errors.push(error);
}

// Skips the rest of the line.
function skipLine(
  in source: String,
  inout offset: usize,
  inout byteSurplus: usize,
  inout line: usize,
  inout column: usize
): void {
  while (offset < source.byteLength && source.byteAt(offset) != 10) {
    advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
  }
}

// From the end of a line whose string has none, goes back to before what ends
// a statement there, as `");` or `"; }` would: that much was not its text. A
// bracket that closes one in the text is text.
function returnToLineEnding(in source: String, start: usize, inout offset: usize, inout column: usize): void {
  let open: usize = 0;
  let ending = offset;
  let index = start;
  while (index < offset) {
    const byte = source.byteAt(index);
    const closes = byte == 41 || byte == 93 || byte == 125;
    const ends = open == 0 && (closes || byte == 44 || byte == 59 || isWhitespace(byte));
    if (!ends) ending = offset;
    else if (ending == offset) ending = index;
    if (byte == 40 || byte == 91 || byte == 123) open = open + 1;
    if (closes && open > 0) open = open - 1;
    index = index + 1;
  }
  column = column - (offset - ending);
  offset = ending;
}

function advanceSource(
  in source: String,
  inout offset: usize,
  inout byteSurplus: usize,
  inout line: usize,
  inout column: usize
): void {
  // Native slices use `offset` bytes. Public locations subtract the accumulated
  // UTF-8-byte/UTF-16-unit difference stored in `byteSurplus`.
  const byte = source.byteAt(offset);
  if (byte == 10) {
    offset = offset + 1;
    line = line + 1;
    column = 1;
    return;
  }
  let byteWidth: usize = 1;
  let utf16Width: usize = 1;
  if (byte >= 240) {
    byteWidth = 4;
    utf16Width = 2;
  } else if (byte >= 224) byteWidth = 3;
  else if (byte >= 192) byteWidth = 2;
  offset = offset + byteWidth;
  byteSurplus = byteSurplus + byteWidth - utf16Width;
  column = column + utf16Width;
}

// Skips a block comment. One without an end takes the rest of the source.
function skipBlockComment(
  in source: String,
  baseOffset: usize,
  inout offset: usize,
  inout byteSurplus: usize,
  inout line: usize,
  inout column: usize
): Option<LexerError> {
  const commentOffset = offset - byteSurplus;
  const commentLine = line;
  const commentColumn = column;
  offset = offset + 2;
  column = column + 2;
  while (offset < source.byteLength) {
    if (
      source.byteAt(offset) == 42
      && offset + 1 < source.byteLength
      && source.byteAt(offset + 1) == 47
    ) {
      offset = offset + 2;
      column = column + 2;
      return Option<LexerError>.none;
    }
    advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
  }
  return Option.some(LexerError({
    message: "unterminated block comment",
    offset: baseOffset + commentOffset,
    line: commentLine,
    column: commentColumn,
  }));
}

// Adds the tokens of `source`. Text that is no token becomes an `invalid` one;
// after a comment or raw body without an end, the `eof` token holds the error.
function tokenizeInto(
  inout tokens: Array<Token>,
  inout errors: Array<LexerError>,
  in source: String,
  baseOffset: usize,
  baseLine: usize,
  baseColumn: usize,
  emitEof: boolean
): void {
  let ended = Option<LexerError>.none;
  let offset: usize = 0;
  let byteSurplus: usize = 0;
  let line = baseLine;
  let column = baseColumn;
  let rawHeaderState = RawHeaderState.none;

  while (offset < source.byteLength) {
    const byte = source.byteAt(offset);

    if (isWhitespace(byte)) {
      advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      continue;
    }

    const tokenOffset = offset;
    const tokenCoordinateOffset = offset - byteSurplus;
    const tokenLine = line;
    const tokenColumn = column;

    if (byte == 47 && offset + 1 < source.byteLength && source.byteAt(offset + 1) == 47) {
      offset = offset + 2;
      column = column + 2;
      while (offset < source.byteLength && source.byteAt(offset) != 10) {
        advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      }
      continue;
    }

    if (byte == 47 && offset + 1 < source.byteLength && source.byteAt(offset + 1) == 42) {
      ended = skipBlockComment(source, baseOffset, inout offset, inout byteSurplus, inout line, inout column);
      continue;
    }

    if (byte == 96) {
      const kept = tokens.length;
      const startSurplus = byteSurplus;
      // The first error in the template, and whether it hides where it ends.
      let fault = Option<LexerError>.none;
      let faulty = false;
      let unended = false;
      pushToken(inout tokens, TokenKind.templateStart, "`", baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
      offset = offset + 1;
      column = column + 1;
      let textCoordinateOffset = offset - byteSurplus;
      let textLine = line;
      let textColumn = column;
      let chunkStart = offset;
      let decoded = TextBuffer();

      while (offset < source.byteLength && source.byteAt(offset) != 96) {
        const templateByte = source.byteAt(offset);
        if (templateByte == 92) {
          const escapeCoordinateOffset = offset - byteSurplus;
          const escapeLine = line;
          const escapeColumn = column;
          decoded.appendBytes(source, chunkStart, offset);
          advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          if (offset >= source.byteLength) {
            if (!faulty) {
              fault = Option.some(LexerError({ message: "unterminated template escape", offset: baseOffset + escapeCoordinateOffset, line: escapeLine, column: escapeColumn }));
            }
            faulty = true;
            unended = true;
            break;
          }
          const escaped = source.byteAt(offset);
          if (escaped == 110) decoded.appendAscii(10);
          else if (escaped == 114) decoded.appendAscii(13);
          else if (escaped == 116) decoded.appendAscii(9);
          else if (escaped == 92 || escaped == 96 || escaped == 36) decoded.appendAscii(escaped);
          else if (!faulty) {
            fault = Option.some(LexerError({ message: "unknown template escape", offset: baseOffset + escapeCoordinateOffset, line: escapeLine, column: escapeColumn }));
            faulty = true;
          }
          advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          chunkStart = offset;
          continue;
        }

        if (templateByte == 36 && offset + 1 < source.byteLength && source.byteAt(offset + 1) == 123) {
          decoded.appendBytes(source, chunkStart, offset);
          const text = decoded.finish();
          decoded = TextBuffer();
          if (!text.isEmpty) {
            pushToken(inout tokens, TokenKind.templateText, text, baseOffset + textCoordinateOffset, textLine, textColumn);
          }
          pushToken(inout tokens, TokenKind.templateExpressionStart, "${", baseOffset + offset - byteSurplus, line, column);
          offset = offset + 2;
          column = column + 2;
          const expressionOffset = offset;
          const expressionCoordinateOffset = offset - byteSurplus;
          const expressionLine = line;
          const expressionColumn = column;
          let depth: usize = 0;
          let quote: u8 = 0;

          while (offset < source.byteLength) {
            const expressionByte = source.byteAt(offset);
            if (quote != 0) {
              if (expressionByte == 92) {
                advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                if (offset < source.byteLength) {
                  advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                }
                continue;
              }
              if (expressionByte == quote) quote = 0;
              advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              continue;
            }
            if (expressionByte == 34 || expressionByte == 39 || expressionByte == 96) {
              quote = expressionByte;
              advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              continue;
            }
            if (expressionByte == 47 && offset + 1 < source.byteLength && source.byteAt(offset + 1) == 47) {
              while (offset < source.byteLength && source.byteAt(offset) != 10) {
                advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              }
              continue;
            }
            if (expressionByte == 47 && offset + 1 < source.byteLength && source.byteAt(offset + 1) == 42) {
              match (skipBlockComment(source, baseOffset, inout offset, inout byteSurplus, inout line, inout column)) {
                some(error) => if (!faulty) {
                  fault = Option.some(error);
                  faulty = true;
                }
                none => {}
              }
              continue;
            }
            if (expressionByte == 123) {
              depth = depth + 1;
              offset = offset + 1;
              column = column + 1;
              continue;
            }
            if (expressionByte == 125) {
              if (depth == 0) break;
              depth = depth - 1;
              offset = offset + 1;
              column = column + 1;
              continue;
            }
            advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          }

          if (offset >= source.byteLength) {
            if (!faulty) {
              fault = Option.some(LexerError({ message: "unterminated template interpolation", offset: baseOffset + tokenCoordinateOffset, line: tokenLine, column: tokenColumn }));
            }
            faulty = true;
            unended = true;
            break;
          }
          const expressionSource = source.copyBytes(expressionOffset, offset);
          tokenizeInto(inout tokens, inout errors, expressionSource, baseOffset + expressionCoordinateOffset, expressionLine, expressionColumn, false);
          pushToken(inout tokens, TokenKind.templateExpressionEnd, "}", baseOffset + offset - byteSurplus, line, column);
          offset = offset + 1;
          column = column + 1;
          textCoordinateOffset = offset - byteSurplus;
          textLine = line;
          textColumn = column;
          chunkStart = offset;
          continue;
        }

        advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      }

      if (offset >= source.byteLength && !unended) {
        fault = Option.some(LexerError({ message: "unterminated template literal", offset: baseOffset + tokenCoordinateOffset, line: tokenLine, column: tokenColumn }));
        unended = true;
      }
      if (unended) {
        // The line it starts on is the most it can be known to hold.
        offset = tokenOffset;
        byteSurplus = startSurplus;
        line = tokenLine;
        column = tokenColumn;
        skipLine(source, inout offset, inout byteSurplus, inout line, inout column);
      }
      match (fault) {
        some(error) => {
          pushInvalid(inout tokens, inout errors, kept, error);
          if (!unended) advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          continue;
        }
        none => {}
      }
      decoded.appendBytes(source, chunkStart, offset);
      const text = decoded.finish();
      if (!text.isEmpty) {
        pushToken(inout tokens, TokenKind.templateText, text, baseOffset + textCoordinateOffset, textLine, textColumn);
      }
      pushToken(inout tokens, TokenKind.templateEnd, "`", baseOffset + offset - byteSurplus, line, column);
      offset = offset + 1;
      column = column + 1;
      continue;
    }

    if (isIdentifierStart(byte)) {
      advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      while (offset < source.byteLength && isIdentifierContinue(source.byteAt(offset))) {
        advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      }
      const text = source.copyBytes(tokenOffset, offset);
      const keyword = keywordKind(text);
      if (rawHeaderState == RawHeaderState.attributeName) {
        if (text == "raw") {
          rawHeaderState = RawHeaderState.attributeOpen;
        } else {
          rawHeaderState = RawHeaderState.none;
        }
      } else if (rawHeaderState == RawHeaderState.attributeLanguage) {
        rawHeaderState = RawHeaderState.attributeClose;
      } else if (
        rawHeaderState == RawHeaderState.attributeOpen
        || rawHeaderState == RawHeaderState.attributeClose
      ) {
        rawHeaderState = RawHeaderState.none;
      }
      match (keyword) {
        some(kind) => pushToken(inout tokens, kind, text, baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
        none => pushToken(inout tokens, TokenKind.identifier, text, baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
      }
      continue;
    }

    if (isDigit(byte)) {
      const fault = scanNumber(source, inout offset, inout column);
      if (fault.byteLength > 0) {
        while (offset < source.byteLength && isIdentifierContinue(source.byteAt(offset))) {
          advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
        }
        pushInvalid(inout tokens, inout errors, tokens.length, LexerError({
          message: fault, offset: baseOffset + tokenCoordinateOffset, line: tokenLine, column: tokenColumn,
        }));
        continue;
      }
      pushToken(inout tokens, TokenKind.number, source.copyBytes(tokenOffset, offset), baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
      continue;
    }

    if (byte == 34 || byte == 39) {
      const quote = byte;
      let decoded = TextBuffer();
      let fault = Option<LexerError>.none;
      let faulty = false;
      advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      let chunkStart = offset;

      while (offset < source.byteLength && source.byteAt(offset) != quote) {
        const quotedByte = source.byteAt(offset);
        if (quotedByte == 10) break;
        if (quotedByte != 92) {
          advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          continue;
        }

        decoded.appendBytes(source, chunkStart, offset);
        const escapeCoordinateOffset = offset - byteSurplus;
        const escapeLine = line;
        const escapeColumn = column;
        advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
        if (offset >= source.byteLength) {
          if (!faulty) {
            fault = Option.some(LexerError({ message: "unterminated string escape", offset: baseOffset + tokenCoordinateOffset, line: tokenLine, column: tokenColumn }));
          }
          faulty = true;
          break;
        }
        const escaped = source.byteAt(offset);
        if (escaped == 110) decoded.appendAscii(10);
        else if (escaped == 114) decoded.appendAscii(13);
        else if (escaped == 116) decoded.appendAscii(9);
        else if (escaped == 92 || escaped == 34 || escaped == 39) decoded.appendAscii(escaped);
        else if (!faulty) {
          fault = Option.some(LexerError({ message: "unknown string escape", offset: baseOffset + escapeCoordinateOffset, line: escapeLine, column: escapeColumn }));
          faulty = true;
        }
        if (escaped != 10) advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
        chunkStart = offset;
      }

      // One without an end stops with its line.
      const closed = offset < source.byteLength && source.byteAt(offset) == quote;
      if (!closed && !faulty) {
        fault = Option.some(LexerError({ message: "unterminated string literal", offset: baseOffset + tokenCoordinateOffset, line: tokenLine, column: tokenColumn }));
      }
      match (fault) {
        some(error) => {
          pushInvalid(inout tokens, inout errors, tokens.length, error);
          if (closed) advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          else returnToLineEnding(source, tokenOffset + 1, inout offset, inout column);
          continue;
        }
        none => {}
      }
      decoded.appendBytes(source, chunkStart, offset);
      advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
      pushToken(inout tokens, TokenKind.string, decoded.finish(), baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
      continue;
    }

    if (
      byte == 46
      && offset + 2 < source.byteLength
      && source.byteAt(offset + 1) == 46
      && source.byteAt(offset + 2) == 46
    ) {
      offset = offset + 3;
      column = column + 3;
      pushToken(
        inout tokens,
        TokenKind.ellipsis,
        "...",
        baseOffset + tokenCoordinateOffset,
        tokenLine,
        tokenColumn
      );
      continue;
    }

    const paired: Option<TokenKind> = offset + 1 < source.byteLength
      ? pairedSymbolKind(byte, source.byteAt(offset + 1))
      : Option<TokenKind>.none;
    match (paired) {
      some(kind) => {
        offset = offset + 2;
        column = column + 2;
        pushToken(inout tokens, kind, source.copyBytes(tokenOffset, offset), baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
        rawHeaderState = rawHeaderAfterSymbol(rawHeaderState, kind);
      }
      none => {
        const single = singleSymbolKind(byte);
        match (single) {
          some(kind) => {
            if (kind == TokenKind.leftBrace && rawHeaderState == RawHeaderState.signature) {
              advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              pushToken(
                inout tokens,
                TokenKind.leftBrace,
                "{",
                baseOffset + tokenCoordinateOffset,
                tokenLine,
                tokenColumn
              );
              const bodyOffset = offset;
              const bodyCoordinateOffset = offset - byteSurplus;
              const bodyLine = line;
              const bodyColumn = column;
              let depth: usize = 0;
              let quote: u8 = 0;
              let unended = false;
              while (true) {
                if (offset >= source.byteLength) {
                  unended = true;
                  break;
                }
                const bodyByte = source.byteAt(offset);
                if (quote != 0) {
                  if (bodyByte == 92) {
                    advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                    if (offset < source.byteLength) {
                      advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                    }
                    continue;
                  }
                  if (bodyByte == quote) quote = 0;
                  advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                  continue;
                }
                if (bodyByte == 34 || bodyByte == 39) {
                  quote = bodyByte;
                  advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                  continue;
                }
                if (
                  bodyByte == 47
                  && offset + 1 < source.byteLength
                  && source.byteAt(offset + 1) == 47
                ) {
                  while (offset < source.byteLength && source.byteAt(offset) != 10) {
                    advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                  }
                  continue;
                }
                if (
                  bodyByte == 47
                  && offset + 1 < source.byteLength
                  && source.byteAt(offset + 1) == 42
                ) {
                  ended = skipBlockComment(source, baseOffset, inout offset, inout byteSurplus, inout line, inout column);
                  continue;
                }
                if (bodyByte == 123) {
                  depth = depth + 1;
                  advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                  continue;
                }
                if (bodyByte == 125) {
                  if (depth == 0) break;
                  depth = depth - 1;
                  advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
                  continue;
                }
                advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              }
              if (unended) {
                const commentError = match (in ended) { some(_) => true; none => false; };
                if (!commentError) {
                  ended = Option.some(LexerError({
                    message: "unterminated raw native body",
                    offset: baseOffset + tokenCoordinateOffset,
                    line: tokenLine,
                    column: tokenColumn,
                  }));
                }
                continue;
              }
              pushToken(
                inout tokens,
                TokenKind.rawBody,
                source.copyBytes(bodyOffset, offset),
                baseOffset + bodyCoordinateOffset,
                bodyLine,
                bodyColumn
              );
              const endCoordinateOffset = offset - byteSurplus;
              const endLine = line;
              const endColumn = column;
              advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
              pushToken(
                inout tokens,
                TokenKind.rightBrace,
                "}",
                baseOffset + endCoordinateOffset,
                endLine,
                endColumn
              );
              rawHeaderState = RawHeaderState.none;
              continue;
            }
            advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
            pushToken(inout tokens, kind, source.copyBytes(tokenOffset, offset), baseOffset + tokenCoordinateOffset, tokenLine, tokenColumn);
            rawHeaderState = rawHeaderAfterSymbol(rawHeaderState, kind);
          }
          none => {
            pushInvalid(inout tokens, inout errors, tokens.length, LexerError({
              message: `unexpected source byte ${byte}`,
              offset: baseOffset + tokenCoordinateOffset,
              line: tokenLine,
              column: tokenColumn,
            }));
            advanceSource(source, inout offset, inout byteSurplus, inout line, inout column);
          }
        }
      }
    }
  }

  match (ended) {
    some(error) => {
      pushToken(inout tokens, TokenKind.eof, copy error.message, error.offset, error.line, error.column);
      errors.push(error);
      return;
    }
    none => {}
  }
  if (emitEof) {
    pushToken(inout tokens, TokenKind.eof, "", baseOffset + offset - byteSurplus, line, column);
  }
}

// The tokens of a source that may hold errors: see `tokenizeInto`.
export function tokenizeAll(in source: String): Array<Token> {
  let tokens = Array<Token>();
  let errors = Array<LexerError>();
  tokenizeInto(inout tokens, inout errors, source, 0, 1, 1, true);
  return tokens;
}

export function tokenize(in source: String): Array<Token> throws LexerError {
  let tokens = Array<Token>();
  let errors = Array<LexerError>();
  tokenizeInto(inout tokens, inout errors, source, 0, 1, 1, true);
  if (errors.length > 0) throw copy errors[0];
  return tokens;
}

export function tokenKindName(kind: TokenKind): String {
  return match (kind) {
    identifier => "identifier";
    number => "number";
    string => "string";
    invalid => "invalid";
    rawBody => "rawBody";
    templateStart => "templateStart";
    templateText => "templateText";
    templateExpressionStart => "templateExpressionStart";
    templateExpressionEnd => "templateExpressionEnd";
    templateEnd => "templateEnd";
    importKeyword => "import";
    exportKeyword => "export";
    internalKeyword => "internal";
    fromKeyword => "from";
    asKeyword => "as";
    functionKeyword => "function";
    asyncKeyword => "async";
    awaitKeyword => "await";
    scopeKeyword => "scope";
    structKeyword => "struct";
    classKeyword => "class";
    traitKeyword => "trait";
    implementsKeyword => "implements";
    enumKeyword => "enum";
    deinitKeyword => "deinit";
    matchKeyword => "match";
    ifKeyword => "if";
    elseKeyword => "else";
    whileKeyword => "while";
    forKeyword => "for";
    ofKeyword => "of";
    breakKeyword => "break";
    continueKeyword => "continue";
    trueKeyword => "true";
    falseKeyword => "false";
    nullKeyword => "null";
    newKeyword => "new";
    constructorKeyword => "constructor";
    publicKeyword => "public";
    privateKeyword => "private";
    readonlyKeyword => "readonly";
    staticKeyword => "static";
    constKeyword => "const";
    letKeyword => "let";
    returnKeyword => "return";
    throwsKeyword => "throws";
    throwKeyword => "throw";
    selectKeyword => "select";
    yieldKeyword => "yield";
    attemptKeyword => "attempt";
    tryKeyword => "try";
    unsafeKeyword => "unsafe";
    weakKeyword => "weak";
    inKeyword => "in";
    instanceofKeyword => "instanceof";
    outKeyword => "out";
    inoutKeyword => "inout";
    comptimeKeyword => "comptime";
    leftParen => "leftParen";
    rightParen => "rightParen";
    leftBrace => "leftBrace";
    rightBrace => "rightBrace";
    leftBracket => "leftBracket";
    rightBracket => "rightBracket";
    colon => "colon";
    question => "question";
    questionQuestion => "questionQuestion";
    comma => "comma";
    semicolon => "semicolon";
    dot => "dot";
    ellipsis => "ellipsis";
    equal => "equal";
    equalEqual => "equalEqual";
    bang => "bang";
    bangEqual => "bangEqual";
    less => "less";
    lessEqual => "lessEqual";
    greater => "greater";
    greaterEqual => "greaterEqual";
    andAnd => "andAnd";
    orOr => "orOr";
    bitAnd => "bitAnd";
    bitOr => "bitOr";
    bitXor => "bitXor";
    shiftLeft => "shiftLeft";
    shiftRight => "shiftRight";
    tilde => "tilde";
    at => "at";
    fatArrow => "fatArrow";
    plus => "plus";
    minus => "minus";
    star => "star";
    slash => "slash";
    percent => "percent";
    eof => "eof";
  };
}
