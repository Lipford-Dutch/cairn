# Loads, in one query per kind, what #project needs on a mixed list of items
# (cards, steps, to-dos, messages, notes, comments), so asking Access about
# each one, or linking to it, takes no query per item.
module ItemProjects
  PATHS = {
    "Card" => { board: :project },
    "Step" => { card: { board: :project } },
    "Todo" => { todo_list: :project },
    "Message" => :project,
    "Note" => :project,
    "ProjectFile" => :project,
    "ProjectLink" => :project
  }.freeze

  def self.preload(records)
    comments = records.grep(Comment)
    ActiveRecord::Associations::Preloader.new(records: comments, associations: :commentable).call
    items = records.grep_v(Comment) + comments.map(&:commentable)
    items.compact.group_by { |item| item.class.name }.each do |name, list|
      ActiveRecord::Associations::Preloader.new(records: list, associations: PATHS.fetch(name)).call
    end
    records
  end
end
