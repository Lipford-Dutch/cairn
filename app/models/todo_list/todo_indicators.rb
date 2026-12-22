# Batch-loaded indicators for to-do rows on list pages (notes present and
# latest agent work request per assigned agent) in a fixed number of queries.
class TodoList::TodoIndicators
  def self.for(todo_lists)
    open_todos = todo_lists.flat_map(&:open_todos)
    return new(Set.new, {}) if open_todos.empty?

    open_ids = open_todos.map(&:id)
    notes_ids = ActionText::RichText
      .where(record_type: "Todo", record_id: open_ids, name: "notes")
      .where.not(body: [ nil, "" ])
      .pluck(:record_id)
      .to_set

    work_by_todo = preload_agent_work(open_todos)
    new(notes_ids, work_by_todo)
  end

  def self.preload_agent_work(open_todos)
    agent_todos = open_todos.select { |todo| todo.assignees.any?(&:agent?) }
    return {} if agent_todos.empty?

    todo_ids = agent_todos.map(&:id)
    assignments_by_todo = Todo::Assignment.where(todo_id: todo_ids).group_by(&:todo_id)
    requests_by_key = WorkRequest
      .where(item_type: "Todo", item_id: todo_ids)
      .order(:id)
      .group_by { |req| [ req.item_id, req.agent_id ] }

    agent_todos.each_with_object({}) do |todo, map|
      agent_ids = todo.assignees.select(&:agent?).map(&:id).to_set
      rows = (assignments_by_todo[todo.id] || []).select { |row| agent_ids.include?(row.member_id) }
      chips = rows.filter_map do |row|
        mine = requests_by_key[[ todo.id, row.member_id ]] || []
        latest = mine.select { |req| req.created_at >= row.created_at }.last
        unfinished = mine.select(&:unfinished?)
        (unfinished + [ latest ]).compact.uniq.max_by(&:id)
      end
      map[todo.id] = chips if chips.any?
    end
  end
  private_class_method :preload_agent_work

  def initialize(notes_ids, work_by_todo)
    @notes_ids = notes_ids
    @work_by_todo = work_by_todo
  end

  def notes?(todo)
    @notes_ids.include?(todo.id)
  end

  def work_requests(todo)
    @work_by_todo[todo.id] || []
  end
end
