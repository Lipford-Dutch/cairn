# Any other path under /api/link/v1: not_found, in Link v1's error shape.
class Api::LinkV1::ErrorsController < Api::LinkV1::BaseController
  skip_before_action :authenticate_connection, :refuse_unless_active

  def not_found
    raise Link::Error.new("not_found", "There is no such Link v1 route.", status: 404)
  end
end
