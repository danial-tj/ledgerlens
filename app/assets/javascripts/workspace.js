// Global navigation and the keyboard-accessible matter finder.
(() => {
  const one = (s, root = document) => root.querySelector(s);
  const drawer = one("#rail");
  const toggle = one("#nav-toggle");
  const shade = one(".scrim");
  const compact = matchMedia("(max-width: 1140px)");
  const body = document.body;
  const finder = one("#finder");
  const field = one("#query");
  const results = Array.from(finder.querySelectorAll(".item"));
  const notes = one("#search-notes");

  function navigation(open) {
    body.classList.toggle("rail-closed", !open);
    body.classList.toggle("drawer-open", open && compact.matches);
    shade.hidden = !open || !compact.matches;
    toggle.setAttribute("aria-expanded", String(open));
    drawer.inert = !open;
    one(".shell").inert = compact.matches && open;
  }
  function initNav() {
    navigation(!compact.matches && localStorage.getItem("rail") !== "closed");
  }
  initNav();
  compact.addEventListener("change", initNav);

  function toggleNav() {
    const opening = drawer.inert;
    navigation(opening);
    if (!compact.matches) localStorage.setItem("rail", opening ? "open" : "closed");
    else (opening ? one(".drawer-close") : toggle).focus();
  }
  toggle.onclick = toggleNav;
  shade.onclick = toggleNav;
  one(".drawer-close").onclick = toggleNav;

  for (const kbd of document.querySelectorAll("kbd[data-mod]")) {
    if (!/Mac|iPhone|iPad/.test(navigator.platform)) kbd.textContent = kbd.textContent.replace("⌘", "Ctrl");
  }

  function search() {
    const q = field.value.trim().toLowerCase();
    results.forEach(item => item.hidden = item === notes || !item.textContent.toLowerCase().includes(q));
    one(".results-list p").hidden = results.some(item => !item.hidden);
    notes.hidden = !q;
    notes.href = "/history?" + new URLSearchParams({ q: field.value.trim() });
  }
  field.oninput = search;
  finder.addEventListener("close", () => {
    field.value = "";
    search();
  });
  finder.addEventListener("keydown", event => {
    const items = results.filter(item => !item.hidden);
    if (!items.length) return;
    const i = items.indexOf(document.activeElement);
    if (event.key === "Enter" && i === -1) {
      event.preventDefault();
      items[0].click();
    }
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (i === 0 && event.key === "ArrowUp") field.focus();
      else if (i < 0 && event.key === "ArrowUp") items.at(-1).focus();
      else items[(i + (event.key === "ArrowDown" ? 1 : -1)) % items.length].focus();
    }
  });
  document.addEventListener("keydown", event => {
    if (one("dialog[open]") || event.defaultPrevented) return;
    if (event.key === "Escape" && body.classList.contains("drawer-open")) toggleNav();
    if (event.target.closest("input:not([type=radio],[type=range]),textarea,select,[contenteditable]")) return;
    const mod = event.ctrlKey || event.metaKey;
    const key = event.key.toLowerCase();
    if (mod && key === "k") {
      event.preventDefault();
      finder.showModal();
    } else if (mod && key === "b") {
      event.preventDefault();
      toggleNav();
    } else if (key === "?") one("#shortcuts").showModal();
  });
  for (const dialog of document.querySelectorAll("dialog")) {
    dialog.addEventListener("click", e => {
      if (e.target !== dialog) return;
      const r = dialog.getBoundingClientRect();
      if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
    });
  }
})();
