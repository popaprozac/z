export struct Color {
  red: u8;
  green: u8;
  blue: u8;

  function total(): i32 {
    return i32(this.red) + i32(this.green) + i32(this.blue);
  }
}

export enum Weight {
  regular,
  bold,
  custom i32,
}

export struct Theme {
  name: String;
  accent: Color;
  shades: Color[2];
  outline: Option<Color>;
  weight: Weight;
  scale: f64 = 1.5;
  note?: String;
}

const INK = Color({ red: 20, green: 20, blue: 24 });

export const DARK: Theme = Theme({
  name: "Dark",
  accent: INK,
  shades: [INK, Color({ red: 60, green: 60, blue: 70 })],
  outline: Option.none,
  weight: Weight.bold,
});

export const PAPER: Color = Color({ red: 250, green: 250, blue: 245 });

// Imported by its constant and a function, never by name.
export struct Shade {
  name: String;
  light: i32;
}

export const PALE: Shade = Shade({ name: "pale", light: 90 });

export function tone(in shade: Shade): String {
  return `${shade.name} ${shade.light}`;
}

// A type alias anywhere in the program leaves other constants as they are.
export type Describe = (text: String) => usize;
