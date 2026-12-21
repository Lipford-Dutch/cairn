# Moves what hangs off an item into another project when the item itself
# moves there (Card::Transfer, Todo::Transfer): its activity, mentions,
# reactions and vote follow it, its search entries are rewritten, and work
# asked of agents under the old project is cancelled, since those agents may
# not be on the new one. What the old project's people chose to show others
# does not follow: the item is hidden from clients and its share links are
# revoked. References between it and the old project's items are dropped, and
# a linked pull request or issue, or the chat message it was sent from, is
# kept in step by the new project.
module Rehoming
  def self.call(item, project, children: [])
    comments = item.comments.to_a
    sources = [ item, *comments ]
    Event.where(eventable: [ *sources, *children ]).update_all(project_id: project.id)
    Mention.where(source: sources).update_all(project_id: project.id)
    Reaction.where(reactable: sources).update_all(project_id: project.id)
    Vote.where(votable: item).update_all(project_id: project.id)
    now = Time.current
    stop_showing(item, project, now)
    item.outgoing_item_links.delete_all
    item.incoming_item_links.delete_all
    item.github_links.update_all(project_id: project.id) if item.respond_to?(:github_links)
    Link::ExternalLink.where(item.is_a?(Card) ? { card_id: item.id } : { todo_id: item.id }).update_all(project_id: project.id) if item.is_a?(Card) || item.is_a?(Todo)
    item.work_requests.unfinished.update_all(status: "cancelled", reason: "its item moved to another project", ended_at: now, updated_at: now)
    item.work_requests.update_all(project_id: project.id)
    [ item, *children, *comments ].each { |record| SearchEntry.refresh(record.reload) }
  end

  # Copies formatted text for a duplicate in another project: each stored file
  # gets its own blob uploaded by `by` so Upload.allowed_on? accepts it there
  # and deleting the original never takes the copy's file with it.
  def self.copy_formatted_text(rich_text, by:)
    body = rich_text&.body
    return nil if body.blank?

    copied = {}
    body.fragment.update do |source|
      source.css(ActionText::Attachment.tag_name).each do |node|
        attachable = ActionText::Attachable.from_node(node)
        next unless attachable.is_a?(ActiveStorage::Blob)

        replacement = copied[attachable.id] ||= attachable.open do |io|
          ActiveStorage::Blob.create_and_upload!(
            io: io,
            filename: attachable.filename,
            content_type: attachable.content_type,
            metadata: { Upload::UPLOADER_KEY => by.id }
          )
        end
        node["sgid"] = replacement.attachable_sgid
      end
    end.to_html
  end

  def self.stop_showing(item, project, now)
    item.update_columns(visible_to_clients: false) if item.has_attribute?(:visible_to_clients)
    return unless item.respond_to?(:share_links)

    item.share_links.where(revoked_at: nil).update_all(revoked_at: now, updated_at: now)
    item.share_links.update_all(project_id: project.id)
  end
  private_class_method :stop_showing
end
