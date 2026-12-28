# One immutable observation per confirmed suggestion. A billing outcome alone is
# ambiguous, so only explicit, opt-in reviewer labels reach the offline dataset.
class ModelFeedback
  def initialize(actor)
    LedgerError.require_role!(actor.reviewer?)
    @scope = actor.workspace.reviews.where(status: %w[exclude keep_both]).where.not(model_evidence: nil)
  end

  def counts
    @scope.group(:feedback).count
  end

  def export
    groups = {}
    rows = @scope.where.not(feedback: nil).order(:id).pluck(:matter_id, :feedback, :model_evidence).map do |matter, label, evidence|
      # Preserve grouping within one snapshot without publishing database IDs.
      group = groups[matter] ||= groups.size + 1
      { group: group, label: label, version: evidence.fetch("version"),
        threshold: evidence.fetch("threshold"), score: evidence.fetch("score"),
        features: evidence.fetch("features").slice(*DuplicateSuggestions::LABELS.keys) }
    end
    { schema: 1, source: "reviewed_suggestions", rows: rows }
  end
end
