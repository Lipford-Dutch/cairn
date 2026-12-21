# Public share links (v0.4). A team member makes one for a card, note or
# message, and sees its address once; they revoke it whenever they like.
# Anyone holding the address reads the item, signed in or not, on a bare
# read-only page: who shared it, and no navigation, comments or other people.
class ShareLinksController < ApplicationController
  include ProjectScoped

  allow_unauthenticated_access only: :show
  skip_before_action :set_project, only: :show
  helper_method :without_signed_ids

  SHAREABLES = { "Card" => ->(project, _access) { Card.in_project(project) },
                 "Note" => ->(project, access) { access.readable(project.notes) },
                 "Message" => ->(project, access) { access.readable(project.messages) } }.freeze

  def show
    @share_link = ShareLink.find_by_token(params[:token])
    return head(:not_found) unless @share_link

    @item = @share_link.shareable
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    response.headers["Referrer-Policy"] = "no-referrer"
    render layout: "share"
  end

  def create
    item = find_shareable
    _link, token = ShareLink.issue!(shareable: item, by: Current.member, expires_in: expiry)
    session[:new_share_url] = share_url(token: token)
    redirect_to polymorphic_path([ @project, item ], anchor: "share-links"), notice: "Share link made. Copy it now; it is not shown again.",
      status: :see_other
  end

  def destroy
    link = @project.share_links.find(params[:id])
    link.revoke!(by: Current.member)
    redirect_to after_revoke_path(link), notice: "Share link revoked.", status: :see_other
  end

  private
    def find_shareable
      scope = SHAREABLES[params[:shareable_type].to_s] or raise ActiveRecord::RecordNotFound
      scope.call(@project, access).find(params[:shareable_id]).tap { |item| require_sight!(item) }
    end

    # Formatted text for the public page: a mention becomes plain "@Name",
    # and no attachment keeps its signed id, which names a record inside Cairn.
    def without_signed_ids(html)
      fragment = Nokogiri::HTML5.fragment(html.to_s)
      fragment.css(ActionText::Attachment.tag_name).each do |node|
        attachable = ActionText::Attachable.from_attachable_sgid(node["sgid"]) if node["sgid"].present?
        if attachable.is_a?(Member)
          node.replace(Nokogiri::XML::Text.new("@#{attachable.name}", fragment.document))
        else
          node.remove_attribute("sgid")
        end
      rescue ActiveRecord::RecordNotFound
        node.remove_attribute("sgid")
      end
      fragment.to_html.html_safe # rubocop:disable Rails/OutputSafety -- sanitized Action Text HTML, rewritten by Nokogiri
    end

    # Back to the list Revoke was pressed in: Admin's or the People page's
    # Public links (share_links/_list), else the item.
    def after_revoke_path(link)
      case params[:from]
      when "admin" then admin_path(anchor: "public-links")
      when "people" then project_people_path(@project, anchor: "public-links")
      else polymorphic_path([ @project, link.shareable ], anchor: "share-links")
      end
    end

    def expiry
      ShareLink::EXPIRIES.fetch(params[:expires_in].to_s, ShareLink::EXPIRIES["7 days"])
    end
end
