# The search index: one row per searchable item (a file or link in Docs &
# Files is indexed by its title, and its file name or address and description) in the FTS5 table
# search_entries (see the migration). It is a cache of the records, so it can
# be dropped and rebuilt at any time (`bin/cairn search rebuild`). Each row keeps
# the item's project; for a draft or a comment on one, the one member who
# may find it; whether a client on the project may see it (client_visible);
# and whether it is finished (done: a completed to-do or step, a card that is
# archived or in its board's last or Done column). Search narrows by these in
# the query and then asks Access about every hit.
class SearchEntry < ApplicationRecord
  # Plain text in a row never holds these, so they can mark matches safely.
  MARK_START, MARK_END = "\u0002", "\u0003"

  # Must match db/migrate/*_create_search_entries.rb (a test checks it).
  COLUMNS = [
    "title", "body",
    "searchable_type UNINDEXED", "searchable_id UNINDEXED",
    "project_id UNINDEXED", "private_to_id UNINDEXED",
    "client_visible UNINDEXED", "done UNINDEXED",
    "tokenize='unicode61 remove_diacritics 2'"
  ].freeze

  # The models that include Searchable, in the order a rebuild visits them.
  MODELS = %w[ Card Step Todo Message Note Comment CalendarEvent CheckInAnswer ProjectFile ProjectLink ].freeze

  class << self
    # Rewrites the item's row from its current title and text.
    def refresh(record)
      remove(record)
      return false if hidden_in_trash?(record)

      execute_sql(<<~SQL, *row_for(record))
        INSERT INTO search_entries (title, body, searchable_type, searchable_id, project_id, private_to_id, client_visible, done)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      SQL
      # Publishing a draft lets everyone find the comments on it.
      record.comments.each { |comment| refresh(comment) } if publishing?(record)
      refresh_dependents(record) if shown_to_clients_changed?(record)
      true
    end

    # Rewrites the rows of what hangs off an item whose client visibility
    # changed: a card's steps, a to-do list's to-dos, and their comments.
    def refresh_dependents(item)
      item.steps.each { |step| refresh(step) } if item.is_a?(Card)
      item.todos.each { |todo| refresh(todo) && todo.comments.each { |comment| refresh(comment) } } if item.is_a?(TodoList)
      item.comments.each { |comment| refresh(comment) } if item.respond_to?(:comments)
    end

    # Rewrites the rows of cards whose column gained or lost finishing status.
    def refresh_cards_in_columns(column_ids)
      ids = Array(column_ids).compact.uniq
      return if ids.empty?

      Card.not_trashed.where(column_id: ids).includes(:column, :rich_text_description, board: :columns).find_each do |card|
        refresh(card)
      end
    end

    def remove(record)
      execute_sql("DELETE FROM search_entries WHERE searchable_type = ? AND searchable_id = ?",
        record.class.name, record.id)
    end

    # Drops the index and fills it again from the records. Returns the number
    # of items indexed.
    def rebuild!
      transaction do
        connection.drop_table :search_entries, if_exists: true
        connection.create_virtual_table :search_entries, :fts5, COLUMNS
        MODELS.sum do |name|
          count = 0
          name.constantize.find_each { |record| count += 1 if refresh(record) }
          count
        end
      end
    end

    private
      def hidden_in_trash?(record)
        record.try(:trashed?) ||
          (record.is_a?(Step) && record.card&.trashed?) ||
          (record.is_a?(Comment) && record.commentable.try(:trashed?))
      end
      def execute_sql(sql, *binds)
        connection.execute(sanitize_sql_array([ sql, *binds ]))
      end

      def row_for(record)
        text = record.respond_to?(:search_text) ? record.search_text : record.try(:formatted_text)&.to_plain_text
        [ plain(record.try(:title)), plain(text),
          record.class.name, record.id, record.project.id, private_to_id(record),
          client_visible?(record) ? 1 : 0, done?(record) ? 1 : 0 ]
      end

      # The same rule as Access for a client: items shown to clients, and
      # what hangs off them. Access still checks every hit.
      def client_visible?(record)
        case record
        when Comment then client_visible?(record.commentable)
        when Step then record.card&.visible_to_clients?
        when Todo then record.todo_list&.visible_to_clients?
        when Card, TodoList, Message, Note, ProjectFile, ProjectLink then record.visible_to_clients?
        else false
        end
      end

      def done?(record)
        case record
        when Card then record.archived_at.present? || record.column&.terminal?
        when Step, Todo then record.completed_at.present?
        else false
        end
      end

      def shown_to_clients_changed?(record)
        record.respond_to?(:saved_change_to_visible_to_clients?) && record.saved_change_to_visible_to_clients?
      end

      # A draft, or a comment on one, is found by the draft's author alone.
      def private_to_id(record)
        return unless record.try(:draft?)

        (record.try(:commentable) || record).author_id
      end

      def publishing?(record)
        record.respond_to?(:comments) && record.has_attribute?(:published_at) &&
          record.saved_change_to_published_at? && !record.draft?
      end

      # One line of text with no control characters.
      def plain(text)
        text.to_s.gsub(/[[:cntrl:]]/, " ").squish
      end
  end
end
