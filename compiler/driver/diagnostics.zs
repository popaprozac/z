import { TextBuffer } from "std/text";
import {
  ModuleResolveError,
} from "../frontend/semantic-model.zs";

export function sourceDiagnostic(
  in path: String,
  lineNumber: usize,
  columnNumber: usize,
  in message: String,
  in source: String
): String {
  return sourceDiagnosticDetail(
    path,
    lineNumber,
    columnNumber,
    "",
    1,
    message,
    source
  );
}

function sourceDiagnosticDetail(
  in path: String,
  lineNumber: usize,
  columnNumber: usize,
  in code: String,
  requestedLength: usize,
  in message: String,
  in source: String
): String {
  let output = TextBuffer();
  if (code.byteLength > 0) {
    output.append(
      `${path}:${lineNumber}:${columnNumber}: error[${code}]: ${message}`
    );
    appendSourceExcerpt(inout output, lineNumber, columnNumber, requestedLength, ` ${message}`, source);
  } else {
    output.append(
      `${path}:${lineNumber}:${columnNumber}: error: ${message}`
    );
    appendSourceExcerpt(inout output, lineNumber, columnNumber, requestedLength, "", source);
  }
  return output.finish();
}

// The source line at `lineNumber`, then a caret under each byte of the span
// and `suffix`. Nothing when the source has no such line.
function appendSourceExcerpt(
  inout output: TextBuffer,
  lineNumber: usize,
  columnNumber: usize,
  requestedLength: usize,
  in suffix: String,
  in source: String
): void {
  let line: usize = 1;
  let lineStart: usize = 0;
  while (line < lineNumber && lineStart < source.byteLength) {
    if (source.byteAt(lineStart) == 10) line = line + 1;
    lineStart = lineStart + 1;
  }
  if (line != lineNumber) return;

  let lineEnd = lineStart;
  while (
    lineEnd < source.byteLength
    && source.byteAt(lineEnd) != 10
    && source.byteAt(lineEnd) != 13
  ) {
    lineEnd = lineEnd + 1;
  }
  output.append(`\n${lineNumber} | `);
  output.append(source.copyBytes(lineStart, lineEnd));
  output.append("\n  | ");
  let column: usize = 1;
  while (column < columnNumber) {
    output.append(" ");
    column = column + 1;
  }
  let length = requestedLength;
  if (length == 0) length = 1;
  let available: usize = 1;
  if (lineEnd > lineStart + columnNumber - 1) {
    available = lineEnd - (lineStart + columnNumber - 1);
  }
  if (length > available) length = available;
  let marker: usize = 0;
  while (marker < length) {
    output.append("^");
    marker = marker + 1;
  }
  output.append(suffix);
}

// The error, then each note in the same shape, then its help.
export function diagnosticMessage(
  in error: ModuleResolveError,
  in source: String
): String {
  const path = copy error.path;
  const line = error.line;
  const column = error.column;
  const code = copy error.code;
  const length = error.length;
  const message = copy error.message;
  let output = TextBuffer();
  output.append(sourceDiagnosticDetail(
    path,
    line,
    column,
    code,
    length,
    message,
    source
  ));
  for (const note of error.notes) {
    output.append(`\n${note.path}:${note.line}:${note.column}: note: ${note.message}`);
    // shortcut: a note in another file prints without its source line; pass
    // the reader of every file here when a diagnostic first has such a note.
    if (note.path == error.path) {
      appendSourceExcerpt(inout output, note.line, note.column, note.length, "", source);
    }
  }
  if (error.help.byteLength > 0) output.append(`\nhelp: ${error.help}`);
  return output.finish();
}
