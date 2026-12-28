class DeskController < ApplicationController
  prepend_before_action :open_local_demo
  before_action :load_matter

  def show
    Matter.transaction do
      @draft = Draft.read(@actor, @matter.id)
      @reviews = @draft[:pending_reviews]
      @can_scan = @actor.reviewer? && @reviews.empty? && DuplicateSuggestions::ENABLED
      @scanning = @can_scan && params[:similar] == "1"
      @reviews = DuplicateSuggestions.for(@matter) if @scanning
    end
    @review = @reviews.find { |r| r[:id].to_s == params[:review] } || @reviews.first
    @pair = @review ? @review[:entry_ids].map { |id| @draft[:entries].find { |e| e[:id] == id } } : []
    @flagged = @draft[:pending_reviews].flat_map { |review| review[:entry_ids] }.to_set
    @samples = DemoScenario.payloads(@matter) if @matter.reference == DemoScenario::REFERENCE
  end

  def audit
    @draft = Draft.read(@actor, @matter.id)
  end

  def history
    @filters = params.permit(:q, :from, :to, :staff, :matter, :state, :page).to_h
    @staff = @actor.workspace.memberships.timekeeper.order(:name)
    @history = BillingHistory.call(@actor, @filters)
  rescue LedgerError => e
    @filter_error = e.message
    render :history, status: :unprocessable_content
  end

  def invoices
    @available = Invoice.available(@matter).to_a
    @blocked = @matter.reviews.pending.exists?
    @invoices = @matter.invoices.order(id: :desc).to_a
    @exports = InvoiceExport.where(invoice_id: @invoices).select(:id, :invoice_id, :version, :completed_at).order(version: :desc)
  end

  def imports
    ref = FixtureImport::MAPPING.dig(@actor.workspace.slug, :matter, "case-41")
    @destination = @matters.find_by(reference: ref) if ref
    @activities = ImportedActivity.where(workspace_id: @actor.workspace_id, matter: @destination, source: FixtureImport::SOURCE)
      .includes(:time_entry, :timekeeper).order(:id) if @destination
    if Clio::Settings.authorized?(@actor)
      @clio_ready = Clio::Settings.new.configured?
      @connection = ClioConnection.find_by(workspace: @actor.workspace, reviewer: @actor)
      @clio_records = ImportedActivity.where(workspace: @actor.workspace, imported_by: @actor)
        .where.not(source: FixtureImport::SOURCE).includes(:matter, :timekeeper).order(last_seen_at: :desc, id: :asc)
      if @connection
        @current_clio, @other_clio = @clio_records.partition do |row|
          row.source == @connection.activity_source && row.missing_since.nil?
        end
      end
    end
  end

  def lab
    @report = DuplicateSuggestions::RESULTS
    @rule = DuplicateSuggestions::RULE
    @feedback = ModelFeedback.new(@actor).counts if @actor.reviewer?
  end

  def feedback
    data = ModelFeedback.new(@actor).export
    send_data JSON.pretty_generate(data), type: "application/json",
      disposition: "attachment", filename: "ledgerlens-feedback.json"
  end

  private

  def open_local_demo
    return unless Rails.env.local?
    session[:actor_id] ||= Membership.find_by!(demo_key: "harbour-reviewer").id
  end

  def load_matter
    @identities = Membership.where(demo_key: DemoScenario::IDENTITIES).includes(:workspace).order(:id)
    @matters = @actor.workspace.matters.order(:reference)
    @matter = params[:matter_id] ? @matters.find(Submission.identifier(params[:matter_id])) : @matters.first!
  end
end
