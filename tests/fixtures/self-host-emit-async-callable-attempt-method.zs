import { thread } from "std/thread";

struct WorkError {
  code: i32;
}

@thread(main)
async function calculate(
  shouldFail: boolean
): i32 throws WorkError {
  if (shouldFail) throw WorkError({ code: 41 });
  return 42;
}

type Operation = @thread(main) async (
  shouldFail: boolean
) => Result<i32, WorkError>;

@thread(main)
function createOperation(): Operation {
  return async (
    shouldFail: boolean
  ): Result<i32, WorkError> => attempt await calculate(shouldFail);
}

@thread(main)
async function main(): i32 {
  const operation = createOperation();
  const result = await operation(true);
  return match (result) {
    success(_) => 1;
    failure(error) => error.code - 41;
  };
}
