// The interface that a call names stands for its id and an untyped pointer.
import console from "std/console";
import shapes from "./native-com-ids.h";

type Shape = shapes.IShape;

const inThisProcess: u32 = 1;

// An id is a value: a function can take one and pass it on.
function make(in kind: shapes.GUID): shapes.IShape throws shapes.HRESULT {
  return try shapes.CreateShape(kind, null, inThisProcess);
}

function nameOf(in list: shapes.IShapeList, index: u32): String throws shapes.HRESULT {
  const item = try list.GetAt<shapes.INamed>(index);
  return try item.get_Name();
}

function describe(in list: shapes.IShapeList, index: u32): String {
  return match (attempt nameOf(list, index)) {
    success(name) => name;
    failure(status) => `no name ${status}`;
  };
}

function draw(): void throws shapes.HRESULT {
  const square = try shapes.CreateShape<shapes.IShape>(shapes.CLSID_Square, null, inThisProcess);
  // The type that the result goes to names the interface too.
  const named: shapes.INamed = try shapes.CreateShape(shapes.CLSID_Square, null, inThisProcess);
  const triangle = try make(shapes.CLSID_Triangle);
  console.log(`${try square.get_Sides()} ${try named.get_Name()} ${try triangle.get_Sides()}`);

  const list = try shapes.CreateShapeList<shapes.IShapeList>();
  try list.Add(square);
  try list.Add(triangle);
  const second = try list.GetAt<Shape>(1);
  console.log(`${try second.get_Sides()}, ${describe(list, 0)}, ${describe(list, 1)}, ${describe(list, 2)}`);

  // Another output comes before the object.
  let slots: u32 = 0;
  const same = try list.Begin<shapes.IUnknown>(out slots);
  console.log(`slots ${slots} list ${same instanceof shapes.IShapeList}`);
  console.log(`squares ${try list.Counts(shapes.CLSID_Square)} folder ${try shapes.CountFolder(shapes.FOLDERID_Shapes)}`);
}

function find(sides: u32): void throws shapes.HRESULT {
  const maybe = try shapes.SearchShape<shapes.IShape>(sides);
  if (maybe != null) console.log(`found ${try maybe.get_Sides()}`);
  else console.log("found nothing");
  // Without a line, an object is promised.
  const shape: shapes.IShape | null = try shapes.FindShape(sides);
  console.log(`promised ${shape != null}`);
}

function main(): i32 {
  match (attempt draw()) {
    success => {}
    failure(status) => console.log(`not drawn ${status}`);
  }
  for (const sides of [u32(3), 5]) {
    match (attempt find(sides)) {
      success => {}
      failure(status) => console.log(`broken promise ${status}`);
    }
  }
  console.log(`left ${shapes.shapes_live()}`);
  return 0;
}
