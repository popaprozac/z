import console from "std/console";

export struct Problem {
  reason: String;
}

// Each instance's method is lowered with this module, before the module
// that names its T has collected the Result that T makes.
export class Job<T> {
  work: async () => T throws Problem;

  async function run(): void {
    const work = this.work;
    const outcome = attempt await work();
    match (outcome) {
      success(value) => console.log("ran");
      failure(problem) => console.log(problem.reason);
    }
  }
}
