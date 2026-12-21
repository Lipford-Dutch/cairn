# Linking a project to a room in a connected chat (SPEC §12.2), from Cairn's
# side. A team member who may change the project pastes the room's address;
# Cairn asks the chat for its preview of that address, which says it is a
# room and gives its id and name, keeps the room as a team-only link and
# tells the chat with link.created, so it mirrors it. Linking a room already
# linked does nothing, except accept it when the chat linked it first.
# Unlinking tells the chat with link.deleted.
#
# A client never links, unlinks or sees a room: Access#team_on? and
# Access#change? are both asked here, not only on the page.
class Link::RoomLink
  class Failed < StandardError; end

  # The active chat connection whose address url is on, if any.
  def self.connection_for(url)
    uri = URI.parse(url.to_s.strip)
    origin = "#{uri.scheme}://#{uri.host.to_s.downcase}#{":#{uri.port}" unless uri.port == uri.default_port}"
    Link::Connection.active.where(peer_app: "techat", peer_origin: origin).detect { |connection| connection.granted_by_peer?("previews:read") }
  rescue URI::InvalidURIError
    nil
  end

  # Is there a chat a team member could link a project to?
  def self.available?
    Link::Connection.active.where(peer_app: "techat").any? { |connection| connection.granted_by_peer?("previews:read") }
  end

  def initialize(project, by:)
    @project, @by = project, by
  end

  # Links the room at url. Returns the link, or raises Failed with a sentence
  # for the person.
  def link!(url)
    check!
    url = url.to_s.strip
    connection = self.class.connection_for(url) or raise Failed, "That is not the address of a room in a connected chat."
    preview = room_preview(connection, url)

    existing = connection.external_links.chat_rooms.for_project_level.find_by(project: @project, remote_id: preview["id"])
    # The chat linked it first and it waits: linking it here accepts it.
    return existing.tap { existing.update!(pending: false) } if existing

    Link::ExternalLink.transaction do
      link = connection.external_links.create!(project: @project, remote_app: "techat", remote_type: "room",
        remote_id: preview["id"], remote_url: preview["url"], title: preview["title"], subtitle: preview["subtitle"],
        status: preview["status"], preview_fetched_at: Time.current, visible_to_clients: false)
      Link::Outbox.link_changed(link, "link.created", by: @by)
      link
    end
  rescue ActiveRecord::RecordInvalid => error
    raise Failed, error.record.errors.full_messages.to_sentence
  end

  # Takes a room link away and tells the chat.
  def unlink!(link)
    check!
    raise ActiveRecord::RecordNotFound unless link.project_id == @project.id && link.chat_room? && link.card_id.nil? && link.todo_id.nil?

    Link::ExternalLink.transaction do
      Link::Outbox.link_changed(link, "link.deleted", by: @by) unless link.connection.revoked?
      link.destroy!
    end
  end

  private
    def check!
      access = Access.new(@by)
      raise ActiveRecord::RecordNotFound unless access.team_on?(@project)

      access.change!(@project)
    end

    def room_preview(connection, url)
      request = { protocol: Link::PROTOCOL, refs: [ { url: url } ] }
      answer = connection.client.post("#{Link::BASE_PATH}/previews", request.to_json, timeout: Link::Client::PREVIEW_TIMEOUT)
      document = answer.json if answer.success?
      unless document.is_a?(Hash) && Link::Schema.valid?(Link::Profile.previews_schema(connection.peer_app), document)
        raise Failed, "#{connection.name} did not answer about that room (#{answer.error_code || answer.status})."
      end

      preview = document.dig("previews", 0, "preview")
      raise Failed, "#{connection.name} does not know that room, or does not share it with Cairn." unless preview.is_a?(Hash)
      raise Failed, "That address is a #{preview["type"]}, not a room." unless preview["type"] == "room"

      preview
    rescue Link::Client::Failed => error
      raise Failed, "#{connection.name} could not be reached: #{error.message}"
    end
end
