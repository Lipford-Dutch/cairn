# Reading a message or a note (a draft only by its author).
class Api::WritingsController < Api::BaseController
  def show
    render json: agent_api.read_item(params[:type], params[:id])
  end
end
