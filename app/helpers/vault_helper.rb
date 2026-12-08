# Docs & Files (v0.3): how a doc, file, link or folder is named, dated and
# linked on the page, and the folders one can be moved into.
module VaultHelper
  TYPE_LABELS = { "all" => "All", "docs" => "Docs", "files" => "Files", "links" => "Links" }.freeze
  SORT_LABELS = { "manual" => "Manual", "newest" => "Newest", "title" => "Title A–Z" }.freeze

  def vault_item_kind(item)
    case item
    when Note then "doc"
    when ProjectFile then "file"
    when ProjectLink then "link"
    when Folder then "folder"
    end
  end

  def vault_item_author(item)
    case item
    when Note then item.author
    when ProjectFile then item.uploaded_by
    else item.created_by
    end
  end

  def vault_item_time(item)
    item.is_a?(Note) ? (item.edited_at || item.published_at || item.created_at) : item.created_at
  end

  def vault_item_path(project, item)
    item.is_a?(Folder) ? project_folder_path(project, item) : polymorphic_path([ project, item ])
  end

  # A short plain excerpt: a doc's text, a file's or link's description, or
  # a link's address.
  def vault_item_excerpt(item)
    case item
    when Note then plain_excerpt(item.body, length: 160) if item.body.present?
    when ProjectLink then truncate((item.description.presence || item.url).to_s.squish, length: 160).presence
    when ProjectFile then truncate(item.description.to_s.squish, length: 160).presence
    end
  end

  # What the page's filter box matches against.
  def vault_filter_text(item)
    parts = [ item.title ]
    parts << item.filename if item.is_a?(ProjectFile)
    parts << item.url if item.is_a?(ProjectLink)
    author = vault_item_author(item)
    parts << author.name if author
    parts.compact.join(" ")
  end

  def vault_file_url(project_file)
    rails_service_blob_path(project_file.file.blob.signed_id, project_file.filename)
  end

  # Choices for a "Move to" select: the top, then every folder of the project
  # as a path, leaving out moving (a folder) and everything inside it.
  def vault_folder_choices(project, moving: nil)
    folders = (@vault_folder_list ||= {})[project.id] ||= project.folders.ordered.to_a
    by_parent = folders.group_by(&:parent_id)
    choices = [ [ "Top of Docs & Files", "" ] ]
    walk = lambda do |parent_id, trail|
      (by_parent[parent_id] || []).each do |folder|
        next if moving.is_a?(Folder) && folder.id == moving.id

        path = trail + [ folder.name ]
        choices << [ path.join(" › "), folder.id ]
        walk.call(folder.id, path) if path.size < Folder::MAX_DEPTH
      end
    end
    walk.call(nil, [])
    choices
  end

  # The page's query string for a type and sort, keeping the other.
  def vault_query(vault, type: vault.type, sort: vault.sort)
    { type: (type unless type == "all"), sort: (sort unless sort == "manual") }.compact
  end

  def vault_location(project, folder, **query)
    folder ? project_folder_path(project, folder, **query) : project_vault_path(project, **query)
  end
end
