# Commenting on a card, to-do, message or note.
class Api::CommentsController < Api::BaseController
  def create
    render json: agent_api.add_comment(params[:type], params[:item_id], body: params.fetch(:body)), status: :created
  end
end
