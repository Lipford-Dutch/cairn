# POST /api/link/v1/pair (SPEC §5.2): another app's owner pasted Cairn's
# address and a code Cairn's owner minted. No bearer token: the one-use code
# is the credential, and every problem with it answers the same, so this is
# no oracle. At most ten attempts a minute from one address.
class Api::LinkV1::PairingsController < Api::LinkV1::BaseController
  skip_before_action :authenticate_connection, :refuse_unless_active

  rate_limit to: 10, within: 1.minute, by: -> { request.remote_ip }, scope: "link-v1-pair",
    with: -> { render_link_error Link::Error.new("rate_limited", "Too many pairing attempts; wait a minute.", status: 429, retry_after: 60) }

  def create
    origin = Link.origin(request)
    raise Link::Error.new("forbidden", "This install's own address is not set (CAIRN_URL).", status: 403) unless Link::Address.origin?(origin)

    render json: Link::Pairing.new(origin: origin).accept(json_body), status: :created
  end
end
