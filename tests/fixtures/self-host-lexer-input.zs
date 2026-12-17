// The stage-1 lexer must treat this comment as trivia.
/* Block comments are trivia too: café 😀.
   Quotes, braces, and line-comment markers are inert here: " } // */
import console from "std/console";

@thread(main)
function show(text: String): void {
  console.log(text);
}

export async function render(in value: i32): String {
  const escaped = "line\nvalue";
  const unicode = "café 😀"; const afterUnicode = unicode;
  const state = `ready ${value >= 1 ? value : 0}; literal \${value}`;
  const unicodeTemplate = `café 😀 ${value} tail`; const afterTemplate = unicodeTemplate;
  const multiline = `begin ${value // interpolation trivia
    + 1} end`;
  const commented = `block ${value /* interpolation
    } remains inside trivia */ + 2} end`;
  await show(`${escaped}: ${state} / ${multiline} / ${commented} / ${afterUnicode} / ${afterTemplate}`);
  return state;
}
