# An agent's owner choosing, by name, who else may start it working (M9).
# Only the owner's own agents are found here.
class Agents::StartersController < ApplicationController
  before_action :set_agent

  def create
    member = Member.person.active.find(params.expect(starter: [ :member_id ])[:member_id])
    @agent.allow_to_start!(member, by: Current.member)
    redirect_to agents_path(anchor: helpers.dom_id(@agent)), notice: "#{member.name} may now start #{@agent.name}.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    redirect_to agents_path(anchor: helpers.dom_id(@agent)), alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def destroy
    member = Member.find(params[:id])
    @agent.disallow_to_start!(member, by: Current.member)
    redirect_to agents_path(anchor: helpers.dom_id(@agent)), notice: "#{member.name} may no longer start #{@agent.name}.", status: :see_other
  end

  private
    def set_agent
      @agent = Current.member.agents.active.find(params[:agent_id])
    end
end
