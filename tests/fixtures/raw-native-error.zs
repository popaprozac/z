@raw(c)
function missing(): i32 {
  return native_name_that_does_not_exist;
}

function main(): i32 {
  return missing();
}
