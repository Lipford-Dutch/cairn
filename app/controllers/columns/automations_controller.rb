# Configures column-driven automation (auto-assign agent and/or auto-open vote)
# for a single board column (v0.4).
class Columns::AutomationsController < ApplicationController
  include ProjectScoped

  before_action :set_column

  def edit
    access.change!(@column)
    @automation = @column.automation || @column.build_automation
    @agents = startable_project_agents
  end

  def update
    access.change!(@column)
    attrs = params.expect(column_automation: [ :auto_assign_agent_id, :auto_enable_vote ])
    @automation = ColumnAutomation.configure!(
      column: @column,
      by: Current.member,
      auto_assign_agent_id: attrs[:auto_assign_agent_id],
      auto_enable_vote: attrs[:auto_enable_vote]
    )

    if @automation.nil?
      redirect_to project_board_path(@project, @column.board), notice: "Column automation cleared.", status: :see_other
    elsif @automation.errors.empty?
      redirect_to project_board_path(@project, @column.board), notice: "Column automation saved.", status: :see_other
    else
      @agents = startable_project_agents
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    access.change!(@column)
    @column.automation&.destroy!
    @column.board.announce_change
    redirect_to project_board_path(@project, @column.board), notice: "Column automation removed.", status: :see_other
  end

  private
    def set_column
      @column = Column.in_project(@project).find(params[:column_id])
    end

    def startable_project_agents
      Member.active.agent.where(id: @project.memberships.select(:member_id))
        .includes(:owned_by).by_name.select { |agent| access.start?(agent) }
    end
end
