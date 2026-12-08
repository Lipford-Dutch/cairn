# "Referenced by": the items whose text points at an item, and where each
# lives, for app/views/backlinks/_list.html.erb.
module BacklinksHelper
  KIND_LABELS = { "Card" => "Card", "Note" => "Note", "Message" => "Message", "Todo" => "To-do" }.freeze

  # The sources of links to an item that the member may see: a draft is its
  # author's alone, so it never shows to anyone else.
  def visible_backlinks(item)
    ItemLink.where(target: item).includes(:source).order(:created_at, :id)
      .filter_map(&:source).uniq.select { |source| access.see?(source) }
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
end
