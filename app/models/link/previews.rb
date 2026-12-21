# Answers a peer's batch of preview refs (SPEC §7, §12.5): for each, in
# order, a plain-text badge (title, status, progress, canonical URL, time) or
# null. A connection sees only projects linked to it (a project started from
# one of its records, or one a person linked and Cairn's team accepted), and
# the cards, to-do lists and to-dos in them, as its profile names them (a chat
# sees projects, cards and to-dos), plus a card or to-do linked on its own
# (one sent from it); anything else, and anything that does not exist, is
# null alike.
class Link::Previews
  CACHE_SECONDS = 300
  PATHS = {
    %r{\A/projects/(\d+)\z} => "project",
    %r{\A/projects/\d+/cards/(\d+)\z} => "card",
    %r{\A/projects/\d+/todo_lists/(\d+)\z} => "todo_list",
    %r{\A/projects/\d+/todos/(\d+)\z} => "todo"
  }.freeze

  def initialize(connection, origin:)
    @connection, @origin = connection, origin
  end

  def answer(refs)
    { protocol: Link::PROTOCOL, cache_seconds: CACHE_SECONDS,
      previews: refs.map { |ref| { ref: ref, preview: preview_for(ref) } } }
  end

  private
    def preview_for(ref)
      type, id = ref.key?("url") ? from_url(ref["url"]) : [ ref["type"], ref["id"] ]
      record = find(type, id)
      preview = record && badge(record)
      return if preview.nil?
      return if ref.key?("url") && preview[:url] != ref["url"]

      preview
    end

    def from_url(url)
      return unless url.start_with?("#{@origin}/")

      path = url.delete_prefix(@origin)
      PATHS.each { |pattern, type| (match = pattern.match(path)) and return [ type, match[1] ] }
      nil
    end

    def find(type, id)
      return unless id.to_s.match?(/\A\d{1,19}\z/)
      return unless Link::Profile.preview_types(@connection.peer_app).include?(type)

      record = case type
      when "project" then Project.find_by(id: id)
      when "card" then Card.not_trashed.find_by(id: id)
      when "todo_list" then TodoList.find_by(id: id)
      when "todo" then Todo.not_trashed.find_by(id: id)
      end
      record if record && linked?(record)
    end

    # A project is linked by an accepted link on the project itself; then
    # everything in it may be previewed. A link on one card or to-do (the
    # message it was sent from) opens that card or to-do and nothing else.
    def linked?(record)
      project = record.is_a?(Project) ? record : record.project
      return false if project.template?

      links = @connection.external_links.accepted
      links.for_project_level.exists?(project: project) ||
        (record.is_a?(Card) && links.exists?(card: record)) || (record.is_a?(Todo) && links.exists?(todo: record))
    end

    def badge(record)
      case record
      when Project
        done, total = Link::Outbox.project_progress(record)
        preview(record, "project", record.name, record.archived? ? "Archived" : "Active", done, total)
      when Card
        done, total = record.progress
        preview(record, "card", record.title, record.column&.name, done, total)
      when TodoList
        progress = record.progress
        status = record.archived? ? "Archived" : (progress.total.positive? && progress.done == progress.total ? "Completed" : "In progress")
        preview(record, "todo_list", record.name, status, progress.done, progress.total)
      when Todo
        preview(record, "todo", record.title, record.completed? ? "Completed" : "Open", nil, nil, subtitle: record.todo_list.name)
      end
    end

    def preview(record, type, title, status, done, total, subtitle: nil)
      { type: type, id: record.id.to_s, url: Link::Outbox.url_for(record, @origin),
        title: Link::ExternalLink.plain(title).to_s, status: Link::ExternalLink.plain(status)&.truncate(40),
        subtitle: Link::ExternalLink.plain(subtitle),
        progress: ({ done: [ done, total ].min, total: total } if total), updated_at: record.updated_at.utc.iso8601 }.compact
    end
end
