# "Referenced by": the items whose text points at an item, and where each
# lives, for app/views/backlinks/_list.html.erb.
module BacklinksHelper
  KIND_LABELS = { "Card" => "Card", "Note" => "Note", "Message" => "Message", "Todo" => "To-do" }.freeze

  # The sources of links to an item that the member may see: a draft is its
  # author's alone, so it never shows to anyone else; one in the trash shows
  # to no one.
  def visible_backlinks(item)
    ItemLink.where(target: item).includes(:source).order(:created_at, :id)
      .filter_map(&:source).uniq.select { |source| !source.trashed? && access.see?(source) }
  end

  def backlink_path(project, item)
    case item
    when Card then project_card_path(project, item)
    when Note then project_note_path(project, item)
    when Message then project_message_path(project, item)
    when Todo then project_todo_path(project, item)
    end
  end

  def backlink_kind(item)
    KIND_LABELS.fetch(item.class.name)
  end

  def markdown_export_path(project, item)
    project_markdown_export_path(project, item.class.name.underscore.pluralize, item, format: :md)
  end

  # Resolves downcased/squished [[Title]] references to items in the project
  # that the current viewer is allowed to see. Never leaks drafts or items
  # outside the viewer's Access scope.
  def resolve_backlink_targets(titles, project:, source: nil)
    return {} if titles.blank? || project.nil?
    return {} unless respond_to?(:access) && access.present?

    wanted = titles.map { |t| t.to_s.squish.downcase }.compact_blank.uniq
    return {} if wanted.empty?

    targets = {}

    if source&.respond_to?(:outgoing_item_links)
      source.outgoing_item_links.includes(:target).each do |link|
        target = link.target
        next unless target && target != source && !target.trashed? && access.see?(target)

        key = target.title.to_s.squish.downcase
        targets[key] ||= target if wanted.include?(key)
      end
    end

    remaining = wanted - targets.keys
    if remaining.any?
      Backlinkable::KINDS.values.each do |class_name|
        break if remaining.empty?

        klass = class_name.constantize
        klass.linkable_in(project).not_trashed.where(klass.arel_table[:title].lower.in(remaining)).each do |item|
          next if item == source || !access.see?(item)

          key = item.title.to_s.squish.downcase
          targets[key] ||= item
        end
        remaining = wanted - targets.keys
      end
    end

    targets
  end
end
