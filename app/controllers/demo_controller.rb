class DemoController < ApplicationController
  skip_before_action :load_actor, only: :identity

  def identity
    key = params[:identity]
    raise ActiveRecord::RecordNotFound unless DemoScenario::IDENTITIES.include?(key)
    actor = Membership.find_by!(demo_key: key)
    session[:actor_id] = actor.id
    respond_to do |format|
      format.html { redirect_to root_path, status: :see_other }
      format.json { render json: { name: actor.name, role: actor.role } }
    end
  end

  def import_activities
    FixtureImport.call(@actor)
    redirect_to imports_path, notice: "Sample activities checked. Exact intervals are available in the review desk.", status: :see_other
  end

  def restart
    matter = DemoScenario.restart!(@actor)
    render json: { matter_id: matter.id }
  end

  def sample
    matter = DemoScenario.load_sample!(@actor)
    session[:actor_id] = @actor.workspace.memberships.find_by!(demo_key: "harbour-reviewer").id
    render json: { matter_id: matter.id }
  end

  def shifted
    matter = DemoScenario.shifted!(@actor)
    redirect_to root_path(matter_id: matter.id, similar: 1, anchor: "review"), status: :see_other
  end
end
