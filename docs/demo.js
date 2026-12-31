// The drawing at the top: one task, with the question that you answer yourself.
(() => {
  const $ = id => document.getElementById(id), demo = document.querySelector(".demo"), helper = $("helper");
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  let run = 0;
  const wait = ms => new Promise(r => setTimeout(r, ms));

  // Below a thing, with the badge near it, and never outside the drawing.
  function near(el) {
    const d = demo.getBoundingClientRect(), r = el.getBoundingClientRect();
    const x = Math.max(0, Math.min(d.width - helper.offsetWidth, r.left - d.left + r.width / 2 - helper.offsetWidth / 2));
    helper.style.setProperty("--x", x + "px");
    helper.style.setProperty("--y", Math.min(d.height - helper.offsetHeight - 26, r.bottom - d.top + 14) + "px");
  }
  function show(line, small = "", asking = false) {
    $("line").textContent = line; $("small").textContent = small;
    $("choice").hidden = !asking; $("badge").classList.toggle("asking", asking);
  }
  async function press(el) { el.classList.add("press"); await wait(calm ? 100 : 420); el.classList.remove("press"); }

  async function play() {
    const me = ++run, gone = () => me !== run, asked = "Tell Rahul I'll be ten minutes late";
    $("sent").hidden = true; $("draft").textContent = ""; $("rahul").classList.remove("on");
    show("“" + asked + "”"); near($("draft"));
    await wait(1700); if (gone()) return;
    show("Clicking Rahul", asked); near($("rahul")); await wait(800); if (gone()) return;
    await press($("rahul")); if (gone()) return; $("rahul").classList.add("on"); await wait(500); if (gone()) return;
    show("Typing", asked); near($("draft")); await wait(500);
    const text = "I'll be ten minutes late.";
    for (let i = 1; i <= text.length; i++) { if (gone()) return; $("draft").textContent = text.slice(0, i); if (!calm) await wait(28); }
    await wait(350); if (gone()) return;
    show("Click “Send”?", "Your turn: say yes or no, or click", true); near($("send"));
  }
  async function answer(yes) {
    const me = ++run;
    if (yes) {
      show("Clicking Send"); await press($("send")); if (me !== run) return;
      $("draft").textContent = ""; $("sent").hidden = false; show("Rahul knows you'll be ten minutes late.");
    } else show("I didn't send it.", "The message is still there, unsent.");
    near($("draft"));
  }
  $("yes").onclick = () => answer(true);
  $("no").onclick = () => answer(false);
  $("again").onclick = play;
  $("copy").onclick = async e => {
    try { await navigator.clipboard.writeText($("cmd").textContent); e.target.textContent = "Copied"; }
    catch { getSelection().selectAllChildren($("cmd")); e.target.textContent = "Press ⌘C"; }
    setTimeout(() => { e.target.textContent = "Copy"; }, 2000);
  };
  addEventListener("resize", () => near($("choice").hidden ? $("draft") : $("send")));
  play();
})();
