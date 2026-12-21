# Moving or duplicating a card to a column on any board the member can change,
# in this project or another. The column is found only among projects the
# member can see (404 otherwise); Card::Transfer then checks change on both.
class Cards::TransfersController < ApplicationController
  include ProjectScoped

  before_action { @card = Card.in_project(@project).find(params[:card_id]) }

  def new
    access.change!(@card)
    @destinations = destination_boards
  end

  def create
    column = Column.joins(:board).where(boards: { project_id: access.projects.select(:id) }).find(transfer_params[:column_id])
    transfer = Card::Transfer.new(card: @card, column: column, by: Current.member, mode: transfer_params[:mode])
    result = transfer.call
    notice = transfer_params[:mode] == "duplicate" ? "Card duplicated." : "Card moved."
    notice += " It is no longer blocked by or blocking cards in #{@project.name}." if transfer.dropped_dependencies.positive?
    redirect_to project_card_path(result.project, result), notice: notice, status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => error
    redirect_to new_project_card_transfer_path(@project, @card), alert: "#{error.message.upcase_first}.", status: :see_other
  end

  private
    def transfer_params
      params.expect(transfer: [ :column_id, :mode ])
    end

    # Every active board, with its columns, in a project the member can change
    # where the Boards tool is turned on.
    def destination_boards
      projects = access.projects.where(archived_at: nil).by_name.select { |project| access.change?(project) && project.tool_enabled?(:boards) }
      Board.active.where(project: projects).includes(:project, :columns).sort_by { |board| [ board.project.name.downcase, board.name.downcase ] }
    end
end
