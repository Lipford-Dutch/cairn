# Moves what hangs off an item into another project when the item itself
# moves there (Card::Transfer, Todo::Transfer): its activity, mentions,
# reactions and vote follow it, its search entries are rewritten, and work
# asked of agents under the old project is cancelled, since those agents may
# not be on the new one.
module Rehoming
  def self.call(item, project, children: [])
    comments = item.comments.to_a
    sources = [ item, *comments ]
    Event.where(eventable: [ *sources, *children ]).update_all(project_id: project.id)
    Mention.where(source: sources).update_all(project_id: project.id)
    Reaction.where(reactable: sources).update_all(project_id: project.id)
    Vote.where(votable: item).update_all(project_id: project.id)
    now = Time.current
    item.work_requests.unfinished.update_all(status: "cancelled", reason: "its item moved to another project", ended_at: now, updated_at: now)
    item.work_requests.update_all(project_id: project.id)
    [ item, *children, *comments ].each { |record| SearchEntry.refresh(record.reload) }
  end
end
