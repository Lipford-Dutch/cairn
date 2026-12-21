# Returns a clean JSON 404 for any unmatched /api/* path instead of Rails' HTML
# error page.
class Api::ErrorsController < ActionController::API
  def not_found
    render json: { error: "Not found." }, status: :not_found
  end
end
