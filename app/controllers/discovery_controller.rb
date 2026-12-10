# What this server is and how a program connects to it, for anyone who asks:
# /llms.txt and /.well-known/cairn.json. They say nothing about who or what
# is in it, not even its version.
class DiscoveryController < ActionController::API
  def llms
    render plain: Cairn::Discovery.llms_txt(request.base_url)
  end

  def cairn
    render json: Cairn::Discovery.document(request.base_url)
  end
end
