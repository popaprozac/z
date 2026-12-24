import console from "std/console";
import video from "./video.h";
import pipe from "./pipe.h";
import render from "./render.h";

// Three headers share ZWindow. video.h.zd and pipe.h.zd each name their own
// release and render.h.zd names none, so they are three types; an `in`
// parameter borrows any of them for the call, and each is freed its own way.
function draw(in window: video.ZWindow): i32 {
  return render.render_width(window) + pipe.pipe_width(in window);
}

function run(): void {
  const window = video.video_open(1);
  const piped = pipe.pipe_open(20);
  const drawn = draw(in window);
  const widths = render.render_width(in piped) + render.render_width_or(in window, 5);
  console.log(`${drawn} ${widths} ${render.render_width_or(null, 5)}`);
  const canvas = video.video_canvas(4);
  const checked = match (attempt render.render_check(in canvas, 5)) {
    success => 0;
    failure(size) => size;
  };
  console.log(`canvas ${render.render_size(canvas)} ${checked}`);
  const found = video.video_find(7);
  if (found != null) console.log(`found ${render.render_width(found)}`);
}

function main(): i32 {
  run();
  console.log(`closed ${video.video_closed()} ${pipe.pipe_closed()}`);
  return 0;
}
