import { thread } from "std/thread";

export trait AsyncService {
  async function invoke(): i32;
}

export trait MainReadable {
  @thread(main)
  function read(): i32;
}
