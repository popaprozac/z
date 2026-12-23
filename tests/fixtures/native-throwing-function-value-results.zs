import console from "std/console";

// A `try` call through a function value, or a field nothing calls, is the
// only place each Result<T, NotReady> below appears: no `attempt` names one.
enum NotReady {
  loading,
}

enum Kind {
  primary,
  plain,
}

struct Font {
  size: f64;
}

type ReadCount = () => u32 throws NotReady;

struct Props {
  text: () => String throws NotReady;
  font: () => Font throws NotReady;
  kind: () => Kind throws NotReady;
  enabled: () => boolean throws NotReady;
  opacity: () => f64 throws NotReady;
  count: ReadCount;
  lines: () => Array<String> throws NotReady;
  // Never called.
  unused: () => i64 throws NotReady;
  nested: Array<() => i16 throws NotReady>;
}

function render(in props: Props): void throws NotReady {
  const text = try props.text();
  const font = try props.font();
  const kind = try props.kind();
  const enabled = try props.enabled();
  const opacity = try props.opacity();
  const count = try props.count();
  const lines = try props.lines();
  const label = match (kind) {
    primary => "primary";
    plain => "plain";
  };
  console.log(`${text} ${font.size} ${label} ${enabled} ${opacity} ${count} ${lines.length} ${lines[1]}`);
}

function show(read: () => i32 throws NotReady): void throws NotReady {
  const value = try read();
  console.log(`${value}`);
}

function main(): i32 {
  const props = Props({
    text: () => "hello",
    font: () => Font({ size: 12.5 }),
    kind: () => Kind.primary,
    enabled: () => true,
    opacity: () => 0.5,
    count: () => 3,
    lines: () => Array<String>("a", "b"),
    unused: () => 9,
    nested: Array<() => i16 throws NotReady>(),
  });
  match (attempt render(props)) {
    success => {}
    failure(_) => console.log("render failed");
  }
  match (attempt show(() => 21)) {
    success => {}
    failure(_) => console.log("show failed");
  }
  return 0;
}
