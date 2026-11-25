import console from "std/console";

// `copy` of a view makes an owned copy of what the view looks at. The owner
// stays where it is, and the copy outlives it.

enum Status { ready String, idle }

struct Summary {
  words: i32;
  note: String;
}

struct Document {
  title: String;
  tags: Array<String>;
  status: Status;
  summary: Summary;
}

struct Library {
  current: Document;

  function document(): view Document {
    return this.current;
  }

  function summary(): view Summary {
    return this.current.summary;
  }
}

function describe(in status: Status): String {
  return match (in status) {
    ready(text) => `ready ${text}`;
    idle => "idle";
  };
}

function build(): Library {
  let tags = Array<String>();
  tags.push("draft");
  tags.push("long enough to need storage");
  return Library({
    current: Document({
      title: "Draft one",
      tags,
      status: Status.ready("for review"),
      summary: Summary({ words: 120, note: "a first note that owns storage" }),
    }),
  });
}

// The copy is returned after the library it came from is gone.
function snapshot(): Document {
  const library = build();
  const copied = copy library.document();
  return copied;
}

function main(): i32 {
  let library = build();
  const document = copy library.document();
  const summary = copy library.summary();

  // Changing the owner does not reach the copies.
  library.current.title = "Second draft";
  library.current.tags.push("later");
  library.current.status = Status.idle;
  library.current.summary.note = "rewritten";
  library.current.summary.words = 7;

  console.log(`${document.title} | ${library.current.title}`);
  console.log(`${document.tags.length} | ${library.current.tags.length}`);
  const copiedStatus = describe(document.status);
  const ownerStatus = describe(library.current.status);
  console.log(`${copiedStatus} | ${ownerStatus}`);
  console.log(`${summary.words} ${summary.note} | ${library.current.summary.words} ${library.current.summary.note}`);
  console.log(`${document.summary.note}`);

  const kept = snapshot();
  console.log(`${kept.title} ${kept.tags.length} ${kept.summary.words}`);
  return 0;
}
