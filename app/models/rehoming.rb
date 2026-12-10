# Moves what hangs off an item into another project when the item itself
# moves there (Card::Transfer, Todo::Transfer): its activity, mentions,
# reactions and vote follow it, its search entries are rewritten, and work
# asked of agents under the old project is cancelled, since those agents may
# not be on the new one. What the old project's people chose to show others
# does not follow: the item is hidden from clients and its share links are
# revoked. References between it and the old project's items are dropped, and
# a linked pull request or issue is kept in step by the new project.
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
    item.work_requests.unfinished.update_all(status: "cancelled", reason: "its item moved to another project", ended_at: now, updated_at: now)
    item.work_requests.update_all(project_id: project.id)
    [ item, *children, *comments ].each { |record| SearchEntry.refresh(record.reload) }
  end

  def self.stop_showing(item, project, now)
    item.update_columns(visible_to_clients: false) if item.has_attribute?(:visible_to_clients)
    return unless item.respond_to?(:share_links)

    item.share_links.where(revoked_at: nil).update_all(revoked_at: now, updated_at: now)
    item.share_links.update_all(project_id: project.id)
  end
  private_class_method :stop_showing
end
