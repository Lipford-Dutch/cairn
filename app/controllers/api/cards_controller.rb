# Reading a card, adding one to a board, and editing or moving one.
class Api::CardsController < Api::BaseController
  def show
    render json: agent_api.read_item("card", params[:id])
  end

  def create
    render json: agent_api.create_card(board_id: params[:board_id], title: raw(:title), **given(:description, :column_id, :due_on)),
      status: :created
  end

  def update
    render json: agent_api.update_card(params[:id], **given(:title, :description, :due_on, :assignee_ids, :column_id, :position))
  end
end
