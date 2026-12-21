# Cairn as the caller of a peer's previews (SPEC §7, caller rules): refreshes
# the cached chips of a project's links to records in connected apps, in one
# batch of at most 25 per connection, with a 3 second timeout, only for
# links whose URL is on an active connection's own address and only when
# the cache (5 minutes, or what the peer said) has run out, and only for
# records the peer previews (a chat's rooms and threads, never its
# messages). A peer that does not answer leaves the last cached preview in place.
class Link::RemotePreviews
  def self.refresh(links)
    links.select(&:preview_stale?).group_by(&:connection).each do |connection, stale|
      next unless connection.active? && connection.granted_by_peer?("previews:read")

      stale.each_slice(25) { |batch| new(connection).refresh(batch) }
    end
  end

  def initialize(connection)
    @connection = connection
  end

  def refresh(links)
    request = { protocol: Link::PROTOCOL, refs: links.map { |link| { url: link.remote_url } } }
    answer = @connection.client.post("#{Link::BASE_PATH}/previews", request.to_json, timeout: Link::Client::PREVIEW_TIMEOUT)
    document = answer.json if answer.success?
    return unless document.is_a?(Hash) && Link::Schema.valid?(Link::Profile.previews_schema(@connection.peer_app), document)

    links.zip(document["previews"]).each do |link, result|
      preview = result && result["preview"]
      if preview.nil? || preview["url"] != link.remote_url
        link.assign_attributes(preview_missing: true, preview_fetched_at: Time.current)
      else
        link.assign_attributes(title: preview["title"], subtitle: preview["subtitle"], status: preview["status"],
          preview_missing: false, preview_fetched_at: Time.current)
      end
      # Only the cached preview changes, so a row that no longer passes its
      # own checks never stops the chips around it from showing.
      link.save(validate: false)
    end
  rescue Link::Client::Failed => error
    Rails.logger.info("Link: previews from #{@connection.peer_origin} failed: #{error.message}")
  end
end
