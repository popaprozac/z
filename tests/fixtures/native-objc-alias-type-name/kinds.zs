export trait View { function size(): i32; function describe(): String; }
export struct Color { red: f64; }
export struct WebView implements View {
  entry: String;
  zoom: f64 = 1;
  tint?: Color;
  title?: String;
  function size(): i32 { return 1; }
  function describe(): String {
    let shown = `${this.entry} zoom=${this.zoom}`;
    match (in this.tint) {
      some(color) => shown = `${shown} tint=${color.red}`;
      none => shown = `${shown} tint=none`;
    }
    match (in this.title) {
      some(text) => shown = `${shown} title=${text}`;
      none => shown = `${shown} title=none`;
    }
    return shown;
  }
}
