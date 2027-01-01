const one = (group, button) => group.querySelectorAll("button").forEach(b => b.setAttribute("aria-pressed", b === button));

// The phone beside the examples. It plays once when it scrolls into view, and waits for a tap if the visitor prefers less motion.
const asks = document.querySelector(".asks"), drive = document.querySelector("#drive"), frame = drive.querySelector(".phone");
const touch = drive.querySelector(".touch"), play = drive.querySelector("#play"), steps = drive.querySelector("#steps");
const calm = matchMedia("(prefers-reduced-motion: reduce)");
let film, at = 0, playing = false, timers = [], touched = false;
const after = (ms, run) => timers.push(setTimeout(run, ms));
const rest = () => { timers.forEach(clearTimeout); timers = []; touch.className = "touch"; frame.classList.remove("shot"); };
const last = () => film.children.length - 1;

function show(index) {
  at = index;
  film.style.transform = `translateX(${-100 * index}%)`;
  [...film.children].forEach((li, i) => li.setAttribute("aria-hidden", i !== index));
  drive.querySelector("#now-app").textContent = film.children[index].dataset.app;
  drive.querySelector("#now-does").textContent = film.children[index].dataset.does;
  [...steps.children].forEach((b, i) => { b.classList.toggle("seen", i <= index); b.setAttribute("aria-current", i === index ? "step" : "false"); });
}
function label() { play.textContent = playing ? "Pause" : at === last() ? "Replay" : "Play"; }
function stop() { playing = false; rest(); label(); }
function next() {
  rest();
  if (at === last()) return stop();
  const tap = film.children[at].dataset.tap;
  if (tap === "shot") after(1500, () => frame.classList.add("shot"));
  else if (tap) {
    const [x, y] = tap.split(",");
    touch.style.left = x + "%"; touch.style.top = y + "%";
    after(1500, () => touch.classList.add("on"));
    after(2000, () => touch.classList.add("down"));
  }
  after(2500, () => { show(at + 1); touch.className = "touch"; after(900, next); });
}
function start() { if (at === last()) show(0); playing = true; label(); next(); }
function load(id) {
  rest();
  drive.querySelectorAll(".film").forEach(f => { f.hidden = f.id !== id; });
  film = drive.querySelector("#" + id);
  film.querySelectorAll("img").forEach(img => { img.loading = "eager"; });
  steps.replaceChildren(...[...film.children].map((li, i) => {
    const b = document.createElement("button");
    b.type = "button"; b.setAttribute("aria-label", `Step ${i + 1}: ${li.dataset.does}`);
    b.addEventListener("click", () => { touched = true; stop(); show(i); label(); });
    return b;
  }));
  show(0); playing = false; label();
}
load("film-fees");
play.addEventListener("click", () => { touched = true; playing ? stop() : start(); });
asks.addEventListener("click", event => {
  const button = event.target.closest("button");
  if (!button) return;
  one(asks, button);
  touched = true;
  load(button.dataset.film);
  if (!calm.matches) start();
});
new IntersectionObserver(([seen]) => {
  if (!seen.isIntersecting) { if (playing) stop(); }
  else if (!touched && !calm.matches && !playing && at !== last()) start();
}, { threshold: .55 }).observe(frame);

const moods = document.querySelector(".moods"), gem = document.querySelector("#gem"), says = document.querySelector("#gem-says");
moods.addEventListener("click", event => {
  const button = event.target.closest("button");
  if (!button) return;
  one(moods, button);
  gem.src = `assets/opal-${button.dataset.gem}.webp`;
  says.querySelector("b").textContent = button.textContent;
  says.querySelector("span").textContent = button.dataset.says;
});

const menu = document.querySelector(".menu");
menu.addEventListener("click", event => { if (event.target.closest("a")) menu.open = false; });
document.addEventListener("click", event => { if (!menu.contains(event.target)) menu.open = false; });
document.addEventListener("keydown", event => {
  if (event.key === "Escape" && menu.open) { menu.open = false; menu.querySelector("summary").focus(); }
});

const copy = document.querySelector("#copy");
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(document.querySelector("#build").textContent);
    copy.textContent = "Copied";
  } catch {
    copy.textContent = "Couldn’t copy. Select the text instead";
  }
  setTimeout(() => { copy.textContent = "Copy commands"; }, 2500);
});
