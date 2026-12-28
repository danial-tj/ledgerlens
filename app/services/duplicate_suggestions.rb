# Only run on a reviewer's request. Scores have no authority to change a bill.
class DuplicateSuggestions
  RULE = JSON.parse(Rails.root.join("evaluation/scorer.json").read)
  RESULTS = JSON.parse(Rails.root.join("evaluation/comparison.json").read)
  ENABLED = RESULTS.fetch("advisory_eligible") && RESULTS.fetch("version") == RULE.fetch("version")
  WINDOW = RULE.fetch("window_minutes") * 60
  PREFIX = "Suggested by model v#{RULE.fetch("version")}"
  LABELS = {
    "containment" => "Expanded term coverage", "overlap" => "Time overlap",
    "note_similarity" => "Raw word similarity", "start_gap" => "Start delay",
    "duration_gap" => "Duration difference", "relative_duration_gap" => "Relative duration gap",
    "adjacent" => "Back-to-back entries"
  }.freeze

  def self.for(matter)
    decided = matter.reviews.pluck(:first_entry_id, :second_entry_id).to_set
    rows = matter.time_entries.where(included: true).where.missing(:reservation)
      .order(:timekeeper_id, :started_at, :id).to_a
    candidates = []
    rows.each_with_index do |a, i|
      j = i + 1
      while (b = rows[j]) && a.timekeeper_id == b.timekeeper_id && b.started_at - a.started_at <= WINDOW
        ids = [a.id, b.id].sort
        if !decided.include?(ids) && (suggestion = compare(a, b))
          candidates << suggestion
        end
        j += 1
      end
    end
    candidates.sort_by { |c| [-c[:score], c[:entry_ids]] }
  end

  def self.compare(a, b)
    return unless ENABLED && a.matter_id == b.matter_id && a.timekeeper_id == b.timekeeper_id
    seconds = (a.started_at - b.started_at).abs.to_i
    gap = (a.duration_seconds - b.duration_seconds).abs
    return if seconds > WINDOW || (seconds.zero? && gap.zero?)

    shared = [0, [a.ended_at, b.ended_at].min.to_i - [a.started_at, b.started_at].max.to_i].max
    overlap = shared.fdiv(a.duration_seconds + b.duration_seconds - shared)
    left, right = [a, b].map { |entry| entry.note.downcase.scan(/[a-z0-9]+/).to_set }
    x, y = [left, right].map { |words| normalize(words) }
    coverage = (x & y).size.fdiv([1, [x.size, y.size].min].max)
    values = {
      "duration_gap" => gap / 60.0, "start_gap" => seconds / 60.0, "overlap" => overlap,
      "note_similarity" => (left & right).size.fdiv([1, (left | right).size].max),
      "containment" => coverage, "adjacent" => (a.ended_at == b.started_at || b.ended_at == a.started_at) ? 1 : 0,
      "relative_duration_gap" => gap.fdiv([a.duration_seconds, b.duration_seconds].max)
    }
    model = RULE.fetch("model")
    parts = model.fetch("weights").to_h { |key, weight| [key, weight * values.fetch(key)] }
    logit = model.fetch("intercept") + parts.values.sum
    score = 1.0 / (1.0 + Math.exp(-logit.clamp(-700, 700)))
    return if score < RULE.fetch("threshold")

    ids = [a.id, b.id].sort
    { id: ids.join("-"), entry_ids: ids, score: score, delay: seconds,
      contributions: parts, evidence: { version: RULE.fetch("version"), score: score,
        threshold: RULE.fetch("threshold"), features: values },
      coverage: (coverage * 100).round, shared: shared, gap: gap,
      reason: "#{PREFIX} · score #{score.round(3)} · #{seconds}s apart · #{shared}s overlap" }
  end

  def self.normalize(words)
    words.flat_map { |word| RULE.fetch("terms").fetch(word, word).split }.to_set
  end
  private_class_method :normalize
end
