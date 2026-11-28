# The places a member was @mentioned, newest first, each still visible to
# them: Access is asked about the source (a comment, card, to-do, message or
# note) every time, since they may have left the project since.
class Mention::Inbox
  LIMIT = 100

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  def mentions(limit: LIMIT)
    list = Mention.where(member: @member, project_id: @access.projects.select(:id))
      .newest_first.limit(limit).includes(:project, { mentioned_by: :owned_by }, :source).to_a
    ItemProjects.preload(list.map(&:source))
    list.select { |mention| @access.see?(mention.source) }
  end
end
