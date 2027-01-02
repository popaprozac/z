// What a header can't say about a COM call, said in its `.zd`: a result or an
// argument that may be null, a success code that matters, named outputs, and a
// struct that C reads through a pointer.
import console from "std/console";
import com from "./native-com-corrections.h";

// Lines for INode, whose methods an INode2 has too.
function parents(): void throws com.HRESULT {
  const root = try com.CreateNode("root");
  const leaf = try com.CreateNode("leaf");
  const above = try root.get_Parent();
  console.log(`root has a parent ${above != null}`);
  try leaf.put_Parent(root);
  const parent = try leaf.get_Parent();
  if (parent != null) {
    console.log(`leaf is in ${try parent.get_Name()} depth ${try leaf.get_Depth()}`);
    try parent.put_Name(null);
  }
  console.log(`now ${try root.get_Name()} owners ${root.CountOwners(null)} ${root.CountOwners(leaf)}`);
  try leaf.put_Parent(null);
  console.log(`depth ${try leaf.get_Depth()} owners ${root.CountOwners(root)}`);
  try leaf.put_Name("twig");
  console.log(`renamed ${try leaf.get_Name()}`);
}

function icons(): void throws com.HRESULT {
  const node = try com.CreateNode("icon");
  const icon = try node.get_Icon();
  console.log(`icon ${com.node_is_icon(icon)}`);
  try node.put_Icon(icon, "same");
  try node.put_Icon(null, "none");
  match (attempt node.put_Icon(null, "")) {
    success => console.log("not refused");
    failure(status) => console.log(`refused ${status}`);
  }
}

function codes(): void throws com.HRESULT {
  const node = try com.CreateNode("list");
  const first = node.Refresh();
  const second = node.Refresh();
  console.log(`refreshed ${first} ${second}`);
  let value;
  let code = node.Next(out value);
  while (code == 0) {
    console.log(`next ${value}`);
    code = node.Next(out value);
  }
  console.log(`end ${code}`);
}

// A named output is filled even when the call fails, and what it held is let go.
function outputs(): void throws com.HRESULT {
  const root = try com.CreateNode("root");
  const node = try com.CreateNode("node");
  let name = `before ${1}`;
  let value;
  try node.GetHeader(0, out name, out value);
  console.log(`${name}: ${value}`);
  match (attempt node.GetHeader(1, out name, out value)) {
    success => console.log("a second header");
    failure(status) => console.log(`${status} "${name}" "${value}"`);
  }
  let width;
  let wide;
  let widest: com.INode | null = null;
  match (attempt node.Measure(out width, out wide, out widest)) {
    success => console.log("measured");
    failure(status) => console.log(`${status} ${width} ${wide} ${widest == null}`);
  }
  try node.put_Parent(root);
  try node.Measure(out width, out wide, out widest);
  try node.Measure(out width, out wide, out widest);
  if (widest != null) console.log(`${width} ${wide} ${try widest.get_Name()} owners ${root.CountOwners(null)}`);
}

function clip(in node: com.INode2, in area: com.NodeArea): void {
  match (attempt node.Clip(area)) {
    success(size) => console.log(`clipped ${size}`);
    failure(status) => console.log(`nothing left ${status}`);
  }
}

// Each line says that the pointer leads to one struct.
function areas(): void throws com.HRESULT {
  const node = try com.CreateNode("area");
  const whole = com.NodeArea({ left: 0.0, right: 10.0 });
  node.SetArea(whole);
  const wide = com.NodeArea({ left: 2.0, right: 8.5 });
  const narrow = com.NodeArea({ left: 0.0, right: 1.0 });
  clip(node, wide);
  clip(node, narrow);
  console.log(`measured ${try com.MeasureArea(whole, 0.25)}`);
}

// Plain functions that follow COM's rules.
function functions(): void throws com.HRESULT {
  const root = try com.CreateNode("root");
  const found = try com.FindNode("root", root);
  const lost = try com.FindNode("other", root);
  const nowhere = try com.FindNode("root", null);
  console.log(`found ${found != null} ${lost != null} ${nowhere != null}`);
  try com.StartNode(null, "data", null, (status, node): void throws com.HRESULT => {
    if (node == null) return;
    const parent = try node.get_Parent();
    console.log(`started ${try node.get_Name()} alone ${parent == null}`);
  });
  try com.StartNode(null, "more", root, (status, node): void throws com.HRESULT => {
    if (node == null) return;
    const parent = try node.get_Parent();
    if (parent != null) console.log(`started in ${try parent.get_Name()}`);
  });
  try com.StartNode(null, "", root, (status, node): void throws com.HRESULT => {
    console.log(`not started ${status} ${node == null}`);
    throw status;
  });
}

// A line for a handler's Invoke says which arguments may be null.
function handlers(): void throws com.HRESULT {
  const root = try com.CreateNode("root");
  try com.PaintNode(root, false, (node, brush, icon, note): void throws com.HRESULT => {
    const has = com.node_is_icon(icon);
    if (node == null) console.log(`stopped "${note}" ${has}`);
    else console.log(`${note} ${try node.get_Name()} ${has}`);
  });
}

// And a line says which handler may be left out.
function leftOut(): void throws com.HRESULT {
  const node = try com.CreateNode("quiet");
  try node.Tell("nobody", null);
  try com.TellNode(node, null);
  console.log(`still ${try node.get_Name()}`);
  const word = `heard ${1}`;
  try node.Tell("loud", move (status, told): void throws com.HRESULT => {
    if (told != null) console.log(`${word} ${try told.get_Name()}`);
  });
  try com.TellNode(node, (status, told): void throws com.HRESULT => {
    console.log(`told ${told != null}`);
  });
}

function main(): i32 {
  match (attempt parents()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt icons()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt codes()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt outputs()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt areas()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt handlers()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt leftOut()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt functions()) { success => {} failure(status) => console.log(`thrown ${status}`); }
  console.log(`left ${com.node_live_objects()} ${com.node_live_texts()}`);
  return 0;
}
