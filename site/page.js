const one = (group, button) => group.querySelectorAll("button").forEach(b => b.setAttribute("aria-pressed", b === button));

const asks = document.querySelector(".asks"), screen = document.querySelector("#example-screen");
asks.addEventListener("click", event => {
  const button = event.target.closest("button");
  if (!button) return;
  one(asks, button);
  screen.src = button.dataset.src;
  screen.alt = button.dataset.alt;
});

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
