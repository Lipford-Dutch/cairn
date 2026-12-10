# Loads, in one query per kind, what #project needs on a mixed list of items
# (cards, steps, to-dos, messages, notes, events, answers, comments), so
# asking Access about each one, or linking to it, takes no query per item. A
# kind with no path here is left as it is: it costs a query, never an error.
module ItemProjects
  PATHS = {
    "Card" => { board: :project },
    "Step" => { card: { board: :project } },
    "Todo" => { todo_list: :project },
    "Message" => :project,
    "Note" => :project,
    "ProjectFile" => :project,
    "ProjectLink" => :project,
    "CalendarEvent" => :project,
    "CheckInAnswer" => { check_in: :project }
  }.freeze

  def self.preload(records)
    comments = records.grep(Comment)
    ActiveRecord::Associations::Preloader.new(records: comments, associations: :commentable).call
    items = records.grep_v(Comment) + comments.map(&:commentable)
    items.compact.group_by { |item| item.class.name }.each do |name, list|
      next unless (path = PATHS[name])

      ActiveRecord::Associations::Preloader.new(records: list, associations: path).call
    end
    records
  end
end
