# Items in one project that a member can link to with [[Title]] from the
# editor's [[ prompt: cards, docs, messages and to-dos, filtered by title and
# gated by Access so clients see only client-visible items and drafts stay
# private to their author.
class LinkSuggestions
  Item = Data.define(:kind, :title, :updated_at, :id)

  KIND_LABELS = {
    "Card" => "Card",
    "Note" => "Doc",
    "Message" => "Message",
    "Todo" => "To-do"
  }.freeze
  LIMIT = 25

  attr_reader :query

  def initialize(member, project, query = nil)
    @member = member
    @project = project
    @access = Access.new(member)
    @query = query.is_a?(String) ? query.squish.first(Search::MAX_LENGTH) : ""
  end

  def items
    return [] unless @project && @access.see?(@project)

    records = (cards + docs + messages + todos).select { |record| @access.see?(record) }
    sorted = records.sort_by do |record|
      prefix = query.present? && record.title.downcase.start_with?(query.downcase) ? 0 : 1
      [ prefix, -record.updated_at.to_f, -record.id ]
    end

    sorted.first(LIMIT).map do |record|
      Item.new(kind: KIND_LABELS.fetch(record.class.name), title: record.title, updated_at: record.updated_at, id: record.id)
    end
  end

  private
    def cards
      scope = Card.in_project(@project).not_trashed.includes(:board)
      scope = scope.where(visible_to_clients: true) if client?
      filter_title(scope, Card).order(updated_at: :desc, id: :desc).limit(LIMIT).to_a
    end

    def docs
      scope = @access.readable(@project.notes.not_trashed)
      scope = scope.where(visible_to_clients: true) if client?
      filter_title(scope, Note).order(updated_at: :desc, id: :desc).limit(LIMIT).to_a
    end

    def messages
      scope = @access.readable(@project.messages.not_trashed)
      scope = scope.where(visible_to_clients: true) if client?
      filter_title(scope, Message).order(updated_at: :desc, id: :desc).limit(LIMIT).to_a
    end

    def todos
      scope = Todo.in_project(@project).not_trashed.includes(:todo_list)
      scope = scope.joins(:todo_list).where(todo_lists: { visible_to_clients: true }) if client?
      filter_title(scope, Todo).order(updated_at: :desc, id: :desc).limit(LIMIT).to_a
    end

    def client?
      @client ||= @access.client_on?(@project)
    end

    def filter_title(scope, model)
      words.reduce(scope) do |narrowed, word|
        narrowed.where(model.arel_table[:title].matches("%#{model.sanitize_sql_like(word)}%", "\\"))
      end
    end

    def words
      @words ||= query.downcase.split.first(Search::MAX_WORDS)
    end
end
