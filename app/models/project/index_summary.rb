# Batch-loaded counts and timestamps for the projects index so each row renders
# live card counts, open to-dos, and last activity without N+1 queries.
class Project::IndexSummary
  def self.for(projects)
    ids = projects.map(&:id)
    return new({}, {}, {}) if ids.empty?

    card_counts = Card.active.joins(:board).where(boards: { project_id: ids }).group("boards.project_id").count
    todo_counts = Todo.open.joins(:todo_list).where(todo_lists: { project_id: ids, archived_at: nil }).group("todo_lists.project_id").count
    last_activity = Event.where(project_id: ids).group(:project_id).maximum(:created_at)

    new(card_counts, todo_counts, last_activity)
  end

  def initialize(card_counts, todo_counts, last_activity)
    @card_counts = card_counts
    @todo_counts = todo_counts
    @last_activity = last_activity
  end

  def cards_count(project)
    @card_counts[project.id].to_i
  end

  def open_todos_count(project)
    @todo_counts[project.id].to_i
  end

  def last_activity_at(project)
    @last_activity[project.id] || project.updated_at
  end
end
