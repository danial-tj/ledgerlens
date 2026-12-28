class InvoicesController < ApplicationController
  before_action :load_matter
  rescue_from LedgerError, with: :show_problem

  def create
    FreezeInvoice.call(@actor, @matter.id, params[:entry_ids])
    redirect_to invoices_path(matter_id: @matter.id), notice: "Draft frozen. The PDF is queued.", status: :see_other
  end

  def update
    FreezeInvoice.edit(@actor, @matter.id, params[:id], params[:version], params[:memo])
    redirect_to invoices_path(matter_id: @matter.id), notice: "Memo saved.", status: :see_other
  end

  def download
    export = @matter.invoices.find(params[:id]).invoice_exports.find_by!(version: Submission.identifier(params[:version]))
    raise LedgerError.new("pending", "PDF pending.", 409) unless export.completed_at
    send_data export.document, filename: export.filename, type: "application/pdf", disposition: "attachment"
  end

  def retry_export
    LedgerError.require_role!(@actor.reviewer?)
    @matter.invoices.find(params[:id]).invoice_exports.outstanding.find_each(&:enqueue)
    redirect_to invoices_path(matter_id: @matter.id), notice: "Requested PDF recovery.", status: :see_other
  end

  private

  def load_matter
    @matter = @actor.workspace.matters.find(Submission.identifier(params[:matter_id]))
  end

  def show_problem(error)
    return render json: { error: error.code }, status: error.status unless @matter && @actor.reviewer?
    flash[:submitted_memo] = params[:memo] if error.code == "stale_version"
    redirect_to invoices_path(matter_id: @matter.id), alert: error.message, status: :see_other
  end
end
