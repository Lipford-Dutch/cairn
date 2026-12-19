# What this server is and how a program connects to it, for anyone who asks:
# /llms.txt and /.well-known/cairn.json. They say nothing about who or what
# is in it, not even its version. /.well-known/lipford-dutch.json is Link
# v1's, which the protocol says carries the version.
class DiscoveryController < ActionController::API
  def llms
    render plain: Cairn::Discovery.llms_txt(request.base_url)
  end

  def cairn
    render json: Cairn::Discovery.document(request.base_url)
  end

  # Link v1 discovery (SPEC §4): the protocol, the app, its version, an opaque
  # install id and where the Link endpoints are. No names, counts or emails.
  def link
    expires_in 5.minutes, public: true
    render json: { protocol: Link::PROTOCOL, app: Link::APP, version: Cairn::VERSION, instance_id: Link::Identity.instance_id,
      endpoints: { link: Link::BASE_PATH, mcp: "/mcp" } }
  end
end
