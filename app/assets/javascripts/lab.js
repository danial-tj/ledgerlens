(() => {
  const experiment = document.getElementById("experiment");
  const { weights, intercept } = JSON.parse(experiment.dataset.model);
  const cutoff = Number(experiment.dataset.threshold);
  const windowMinutes = Number(experiment.dataset.window);
  const terms = new Map(Object.entries(JSON.parse(experiment.dataset.terms)));
  const normalized = words => new Set([...words].flatMap(w => (terms.get(w) ?? w).split(" ")).filter(Boolean));
  const get = id => document.getElementById(id);
  const text = (id, value) => get(id).textContent = value;
  const percent = value => Math.round(value * 100) + "%";
  const breakdown = experiment.querySelector(".score-parts");
  const signed = x => (x > 0 ? "+" : "") + x.toFixed(2);

  function explain(values) {
    const parts = Object.entries(weights).map(([key, weight]) => [key, weight * values[key]]);
    const max = Math.max(0.001, ...parts.map(([, x]) => Math.abs(x)));
    let total = intercept;
    for (const [name, x] of parts) {
      const row = breakdown.querySelector('[data-feature="' + name + '"]');
      row.querySelector("output").textContent = signed(x);
      const bar = row.querySelector("b");
      bar.classList.toggle("negative", x < 0);
      bar.style.width = (50 * Math.abs(x) / max) + "%";
      total += x;
    }
    breakdown.querySelector("[data-logit]").textContent = signed(total);
    return total;
  }

  function compare() {
    const delay = Number(get("delay").value);
    const length = Number(get("length").value);
    const note = get("wording").value.trim();
    text("shift", delay + " min");
    text("duration", length + " min");
    text("timing", "09:" + String(delay).padStart(2, "0") + " · " + length + " min");
    text("comparison-note", note || "No description");
    get("moving-line").style.left = delay / 75 * 100 + "%";
    get("moving-line").style.width = length / 75 * 100 + "%";

    const words = new Set(note.toLowerCase().match(/[a-z0-9]+/g) || []);
    const common = ["client", "call"].filter(word => words.has(word)).length;
    const similarity = common / (2 + words.size - common);
    const shared = Math.max(0, Math.min(15 - delay, length));
    const overlap = shared / (15 + length - shared);
    const gap = Math.abs(15 - length);
    const expanded = normalized(words);
    const coverage = ["client", "call"].filter(w => expanded.has(w)).length / Math.max(1, Math.min(2, expanded.size));
    text("exact", !delay && !gap ? "Flag for review" : "No match");
    breakdown.hidden = delay > windowMinutes;
    if (delay > windowMinutes) {
      text("prediction", "Not scored");
      text("evidence", "The start times are more than " + windowMinutes + " minutes apart. The candidate search skips this pair.");
    } else {
      const logit = explain({ duration_gap: gap, start_gap: delay, overlap, note_similarity: similarity,
        containment: coverage, adjacent: Number(delay === 15), relative_duration_gap: gap / Math.max(15, length) });
      const score = 1 / (1 + Math.exp(-logit));
      text("prediction", (score >= cutoff ? "Flag" : "Pass") + " · " + score.toFixed(3));
      text("evidence", percent(overlap) + " time overlap · " + percent(coverage) +
        " of the shorter note’s terms in common. " + (delay === 15 ? "The calls are back to back. " : "") +
        "Scores from " + cutoff.toFixed(2) + " flag a possible match.");
    }
  }
  experiment.addEventListener("input", compare);
  compare();
})();
