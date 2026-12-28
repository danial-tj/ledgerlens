"use strict";

const $ = (selector, parent = document) => parent.querySelector(selector);
const all = (selector, parent = document) => Array.from(parent.querySelectorAll(selector));
const context = document.body.dataset;
const deskUrl = "/?matter_id=" + context.matter;
const toast = $(".toast");
let timer;

function announce(message) {
  clearTimeout(timer);
  $("span", toast).textContent = message;
  toast.hidden = false;
  timer = setTimeout(() => toast.hidden = true, 5000);
}

$(".toast button").onclick = () => toast.hidden = true;
if (sessionStorage.flash) {
  announce(sessionStorage.flash);
  sessionStorage.removeItem("flash");
}

async function post(url, data, discard = false) {
  const response = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", "Accept": "application/json",
      "X-CSRF-Token": $('meta[name="csrf-token"]').content },
    body: JSON.stringify(data),
    signal: AbortSignal.timeout(15000)
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new Error(body.message || "Request failed. Reload the draft and try again.");
  }
  if (discard) {
    // Simulate losing the acknowledgement after commit. Never use its saved ID or state.
    await response.body?.cancel();
    return;
  }
  return response.json();
}

async function perform(button, task) {
  if (button.disabled) return;
  const original = button.innerHTML;
  const alert = button.closest("dialog")?.querySelector('[role="alert"]');
  if (alert) alert.hidden = true;
  button.disabled = true;
  button.textContent = "Working…";
  try {
    await task();
  } catch (error) {
    const message = error instanceof TypeError || error.name === "TimeoutError"
      ? "Couldn’t reach the server. Reconnect and retry the same request." : error.message;
    if (alert) {
      alert.textContent = message;
      alert.hidden = false;
    } else announce(message);
    button.disabled = false;
    button.innerHTML = original;
  }
}

function localize() {
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  const date = new Intl.DateTimeFormat("en-CA", { weekday: "short", month: "short", day: "numeric", year: "numeric" });
  const clock = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit" });
  const printTime = value => {
    const time = new Date(value);
    return clock.format(time) + (time.getSeconds() ? ":" + String(time.getSeconds()).padStart(2, "0") : "");
  };
  for (const node of all("[data-zone]")) node.textContent = zone.replaceAll("_", " ");
  for (const node of all("[data-at]")) {
    const when = new Date(node.dataset.at);
    node.textContent = date.format(when) + " · " + printTime(when);
  }
  for (const node of all("[data-from]")) {
    const { from, to } = node.dataset;
    const sameDate = date.format(new Date(from)) === date.format(new Date(to));
    node.textContent = printTime(from) + " – " + (sameDate ? "" : date.format(new Date(to)) + " ") + printTime(to);
    node.title = from + " – " + to;
  }
  for (const node of all("[data-local-date]")) node.textContent = date.format(new Date(node.dataset.localDate));
  for (const ruler of all(".ruler")) {
    const start = Date.parse(ruler.dataset.start);
    const end = Date.parse(ruler.dataset.end);
    const seconds = (end - start) / 1000;
    const ticks = seconds % 180 === 0 ? 3 : (seconds >= 60 && seconds % 2 === 0 ? 2 : 1);
    const overnight = date.format(start) !== date.format(end);
    for (let index = 0; index <= ticks; index++) {
      const item = document.createElement("span");
      const stamp = new Date(start + (end - start) * index / ticks);
      item.style.left = index * 100 / ticks + "%";
      item.textContent = printTime(stamp);
      if (overnight && index === ticks) item.textContent += " +";
      if (index === ticks && (overnight || stamp.getSeconds())) item.classList.add("wide-tick");
      item.title = date.format(stamp) + " · " + printTime(stamp);
      ruler.append(item);
    }
  }
  // UTC days may straddle two local dates, or collapse into one.
  const groups = new Map();
  for (const row of all(".entries .entry-row")) {
    const start = new Date($("[data-from]", row).dataset.from);
    const day = new Date(start.getFullYear(), start.getMonth(), start.getDate()).getTime();
    if (!groups.has(day)) {
      const section = row.closest("tbody").cloneNode(false);
      section.append(row.closest("tbody").firstElementChild.cloneNode(true));
      $("time", section).textContent = date.format(start);
      groups.set(day, section);
    }
    groups.get(day).append(row);
  }
  for (const section of all(".entries tbody")) section.remove();
  for (const day of [...groups.keys()].sort((a, b) => b - a)) $(".entries").append(groups.get(day));
}
localize();

for (const button of all("[data-open]")) {
  button.onclick = () => document.getElementById(button.dataset.open).showModal();
}
for (const button of all("[data-close]")) button.onclick = () => button.closest("dialog").close();
for (const menu of all(".menu")) {
  document.addEventListener("click", e => { if (!menu.contains(e.target)) menu.open = false; });
  menu.addEventListener("keydown", e => {
    if (e.key === "Escape") { menu.open = false; $("summary", menu).focus(); }
  });
}

function switchRole(identity) {
  return post("/demo/identity", { identity });
}

for (const button of all("[data-switch]")) {
  button.onclick = () => perform(button, async () => {
    await switchRole(button.dataset.switch);
    if (button.hasAttribute("data-reopen")) sessionStorage.openEntry = context.matter;
    location.assign(deskUrl);
  });
}

const statusFilter = $("#status");
if (statusFilter) {
  statusFilter.onchange = () => {
    let count = 0;
    for (const section of all(".entries tbody")) {
      for (const row of all(".entry-row", section)) {
        row.hidden = !["all", row.dataset.status].includes(statusFilter.value);
        if (!row.hidden) count++;
      }
      section.hidden = !$(".entry-row:not([hidden])", section);
    }
    if ($("#no-results")) $("#no-results").hidden = count > 0;
  };
}

const logForm = $("#log-time");
if (logForm) {
  const pendingKey = "entry:" + context.actor + ":" + context.matter;
  const localInput = instant => new Date(instant - instant.getTimezoneOffset() * 60000).toISOString().slice(0, 19);
  const utc = input => new Date(input).toISOString().replace(".000Z", "Z");
  const fields = logForm.elements;
  const saved = JSON.parse(sessionStorage.getItem(pendingKey) || "null");
  const end = new Date();
  end.setSeconds(0, 0);
  fields.start.value = localInput(saved ? new Date(saved.started_at) : new Date(end - 900000));
  fields.end.value = localInput(saved ? new Date(saved.ended_at) : end);
  fields.note.value = saved?.note ?? "";
  if (saved) $("button", logForm).textContent = "Retry entry";
  if (sessionStorage.openEntry === context.matter) {
    sessionStorage.removeItem("openEntry");
    $("#entry").showModal();
  }
  logForm.onsubmit = e => {
    e.preventDefault();
    perform(e.submitter, async () => {
      const previous = JSON.parse(sessionStorage.getItem(pendingKey) || "null");
      const data = { matter_id: Number(context.matter), started_at: utc(fields.start.value),
        ended_at: utc(fields.end.value), note: fields.note.value };
      if (data.started_at >= data.ended_at) throw new Error("End time must follow start time.");
      const identical = previous && Object.keys(data).every(k => previous[k] === data[k]);
      data.client_entry_id = identical ? previous.client_entry_id : crypto.randomUUID();
      sessionStorage.setItem(pendingKey, JSON.stringify(data));
      await post("/api/v1/time_entries", data);
      sessionStorage.removeItem(pendingKey);
      sessionStorage.flash = "Entry saved to the draft.";
      location.assign(deskUrl);
    });
  };
}

const decision = $("#decision");
const walkthrough = $("#walk");
const guideKey = "demo:" + context.matter;
if (decision && $("#confirm")) {
  const selected = () => $('input:checked', decision);
  const reason = decision.elements.reason;
  function preview() {
    const target = selected();
    $("#preview").textContent = target.dataset.amount;
    for (const row of all("[data-track]")) {
      row.classList.toggle("selected", row.dataset.track === target.value);
    }
  }
  decision.onchange = preview;
  preview();
  reason.oninput = () => reason.setCustomValidity("");
  decision.onsubmit = e => {
    e.preventDefault();
    if (!reason.value.trim()) {
      reason.setCustomValidity("Enter a reason for this decision.");
      return reason.reportValidity();
    }
    const action = e.submitter.value;
    const exclude = action === "exclude";
    const target = selected();
    const data = { decision: action, reason: reason.value.trim() };
    if (exclude) data.target_entry_id = Number(target.value);
    $("#confirm-title").textContent = exclude ? "Exclude " + target.dataset.label + "?" : "Keep both entries?";
    const summary = $("#confirm-summary");
    summary.textContent = exclude
      ? "The draft will change from " + summary.dataset.total + " to " + target.dataset.amount + ". The record stays in the audit trail."
      : "Both charges will remain in the draft. The total stays at " + summary.dataset.total + ".";
    $("#confirm-reason").textContent = data.reason;
    if ($("#feedback")) $("#feedback").value = "";
    $("#confirm").showModal();
    const confirm = $("#confirm-decision");
    confirm.onclick = () => perform(confirm, async () => {
      if (decision.dataset.suggestion) {
        const feedback = $("#feedback").value;
        await post("/api/v1/suggestions/decision", { ...data, matter_id: context.matter,
          feedback: feedback || null, entry_ids: JSON.parse(decision.dataset.suggestion) });
        sessionStorage.flash = feedback ? "Decision and feedback saved. See Model lab for results." :
          "Decision saved. The scan now skips this pair.";
        // An identical URL with a fragment only scrolls and leaves the old draft visible.
        history.replaceState(null, "", deskUrl + "&similar=1#review");
        location.reload();
        return;
      }
      await post("/api/v1/reviews/" + decision.dataset.review + "/decision", data);
      if (walkthrough && sessionStorage.getItem(guideKey) === "4") sessionStorage.setItem(guideKey, "5");
      sessionStorage.flash = "Decision saved to the audit trail.";
      location.assign(deskUrl);
    });
  };
}

if (walkthrough) {
  const samples = JSON.parse(walkthrough.dataset.samples);
  const save = (key, discard) => post("/api/v1/time_entries", { ...samples[key], sample_key: key }, discard);
  const role = async name => {
    const key = "harbour-" + name;
    if (context.actor !== key) await switchRole(key);
  };
  const next = step => {
    sessionStorage.setItem(guideKey, String(step));
    location.assign(deskUrl);
  };
  const populate = $("#load-sample");
  if (populate) populate.onclick = () => perform(populate, async () => {
    await post("/demo/sample", {});
    sessionStorage.removeItem(guideKey);
    location.assign(deskUrl);
  });

  const start = $("#start-demo");
  start.onclick = () => perform(start, async () => {
    await role("timekeeper");
    await post("/demo/restart", {});
    next(0);
  });

  const steps = [
    ["Record a client call", "Save the first call and simulate a lost response.", "Save A & drop response"],
    ["Retry the same recording", "The server saved the call. Send the same recording ID twice.", "Retry A twice"],
    ["Log a separate call", "Both retries found A. A later call has the same note but a different time.", "Save B"],
    ["Record the first call again", "Use a different recording ID for the same 15 minutes as A.", "Save C"],
    ["Review the match", "Select C, give a reason and confirm exclusion, or keep both charges.", "Switch to reviewer"],
    ["Replay after refresh", "Resend C as the timekeeper. The saved decision should still apply.", "Replay C"],
    ["Demo complete", "The original decision still applies. No new charge was added.", "Finish"]
  ];
  const key = sessionStorage.getItem(guideKey);
  const step = Number(key);
  if (key !== null && steps[step]) {
    walkthrough.hidden = false;
    if (populate) populate.hidden = true;
    const advance = $("#advance");
    $("#step").textContent = (step < 6 ? (step + 1) + " / 6 · " : "") + steps[step][0];
    $("#instructions").textContent = steps[step][1];
    advance.textContent = steps[step][2];
    const finish = () => {
      sessionStorage.removeItem(guideKey);
      walkthrough.hidden = true;
      if (populate) populate.hidden = false;
      const reviewer = $(".review [data-switch]");
      if (reviewer) reviewer.hidden = false;
    };
    $("#end").onclick = finish;
    if (step === 4 && context.actor === "harbour-reviewer") advance.hidden = true;
    if (step === 4 && $(".review [data-switch]")) $(".review [data-switch]").hidden = true;
    if (step === 6) advance.onclick = finish;
    else advance.onclick = () => perform(advance, async () => {
      if (step === 4) {
        await role("reviewer");
        next(4);
        return;
      }
      await role("timekeeper");
      if (step === 0) await save("A", true);
      if (step === 1) { await save("A"); await save("A"); }
      if (step === 2) await save("B");
      if (step === 3 || step === 5) await save("C");
      next(step + 1);
    });
  }
}
