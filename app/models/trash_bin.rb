# A project's 30-day soft-delete Trash Bin: collects trashed cards, to-dos,
# messages, notes, files and links the member can see, newest trashed first.
class TrashBin
  KINDS = {
    "card" => Card,
    "todo" => Todo,
    "message" => Message,
    "note" => Note,
    "project_file" => ProjectFile,
    "project_link" => ProjectLink
  }.freeze

  LABELS = {
    "card" => "Card",
    "todo" => "To-do",
    "message" => "Message",
    "note" => "Note",
    "project_file" => "File",
    "project_link" => "Link"
  }.freeze

  MODELS = KINDS.values.freeze

  Entry = Data.define(:kind, :label, :record, :title, :trashed_at, :trashed_by, :expires_at)

  def self.kind_for(record)
    KINDS.key(record.class)
  end

  def initialize(project, member)
    @project = project
    @member = member
    @access = Access.new(member)
  end

  def entries
    @entries ||= begin
      rows = []
      KINDS.each do |kind, model|
        scope_for(model).trashed.includes(:trashed_by).each do |record|
          next unless @access.see?(record)

          rows << Entry.new(
            kind: kind,
            label: LABELS.fetch(kind),
            record: record,
            title: record.title,
            trashed_at: record.trashed_at,
            trashed_by: record.trashed_by,
            expires_at: record.trashed_at + Trashable::RETENTION
          )
        end
      end
      rows.sort_by { |entry| [ -entry.trashed_at.to_f, entry.kind, entry.record.id ] }
    end
  end

  def count
    entries.size
  end

  def find_active(kind, id)
    model = KINDS[kind.to_s]
    return nil unless model && id.to_s.match?(/\A\d+\z/)

    record = scope_for(model).not_trashed.find_by(id: id)
    record if record && @access.see?(record)
  end

  def find_trashed(kind, id)
    model = KINDS[kind.to_s]
    return nil unless model && id.to_s.match?(/\A\d+\z/)

    record = scope_for(model).trashed.find_by(id: id)
    record if record && @access.see?(record)
  end

  private
    def scope_for(model)
      if model.respond_to?(:in_project)
        model.in_project(@project)
      else
        model.where(project: @project)
      end
    end
end
