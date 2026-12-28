class BillingHistory
  PER_PAGE = 25
  Result = Data.define(:rows, :count, :page, :pages, :pending_ids)

  def self.call(actor, filters)
    workspace = actor.workspace
    scope = workspace.time_entries.joins(:matter, :timekeeper)
      .where(matters: { workspace_id: workspace.id }, memberships: { workspace_id: workspace.id })
    if filters[:matter].present?
      scope = scope.where(matter: workspace.matters.find(Submission.identifier(filters[:matter])))
    end
    if filters[:staff].present?
      scope = scope.where(timekeeper: workspace.memberships.timekeeper.find(Submission.identifier(filters[:staff])))
    end
    query = filters[:q].to_s.strip
    raise LedgerError.new("query_too_long", "Search using up to 200 characters.") if query.length > 200
    if query.present?
      pattern = "%#{TimeEntry.sanitize_sql_like(query, "!")}%"
      scope = scope.where("time_entries.note LIKE ? ESCAPE '!'", pattern)
    end
    from, to = [:from, :to].map { |key| utc_date(filters[key]) }
    raise LedgerError.new("bad_range", "The end date must be on or after the start date.") if from && to && from > to
    scope = scope.where(started_at: from..) if from
    scope = scope.where("time_entries.started_at < ?", to + 1.day) if to
    case filters[:state]
    when "excluded" then scope = scope.where(included: false)
    when "all" then nil
    else scope = scope.where(included: true)
    end

    TimeEntry.transaction do
      count = scope.count
      pages = [1, (count + PER_PAGE - 1) / PER_PAGE].max
      page = filters[:page].to_i.clamp(1, pages)
      rows = scope.preload(:matter, :timekeeper).order(started_at: :desc, id: :desc)
        .offset((page - 1) * PER_PAGE).limit(PER_PAGE).to_a
      ids = rows.map(&:id)
      pending = workspace.reviews.pending
      pairs = pending.where(first_entry_id: ids).or(pending.where(second_entry_id: ids))
      Result.new(rows, count, page, pages, pairs.pluck(:first_entry_id, :second_entry_id).flatten.to_set)
    end
  end

  def self.utc_date(text)
    return if text.blank?
    raise Date::Error unless /\A\d{4}-\d{2}-\d{2}\z/.match?(text)
    date = Date.iso8601(text)
    raise Date::Error unless date.year.between?(1000, 9998)
    date.to_time(:utc)
  rescue Date::Error
    raise LedgerError.new("bad_date", "Choose a valid date in YYYY-MM-DD format.")
  end
  private_class_method :utc_date
end
