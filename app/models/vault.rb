# One folder of a project's Docs & Files (v0.3), or its top, as one member
# sees it: the folders inside, then the docs (published notes, and the
# member's own drafts), files and links, filtered and sorted. The web page
# asks this; access is checked through the records' own rules
# (Access#readable for docs). Docs & Files is the one place docs live and
# the one place they are ordered.
#
# At the top, a type other than "all" ("All docs") lists that type from every
# folder. A client sees no folders: only what is shown to them, from every
# folder, as one list.
#
#   vault = Vault.new(project, member, folder: nil)
#   vault.folders                       # the folders inside, in their order
#   vault.items(type: "all", sort: "manual")   # docs, files and links, mixed
#   Vault.reorder!(project:, folder:, keys: ["note-3", "file-5"], by:)
class Vault
  TYPES = %w[ all docs files links ].freeze
  SORTS = %w[ manual newest title ].freeze
  # How an item is named in a page and in a reorder: "note-3", "file-5", "link-2".
  KEY_MODELS = { "note" => "Note", "file" => "ProjectFile", "link" => "ProjectLink" }.freeze

  attr_reader :project, :folder, :type, :sort

  def initialize(project, member, folder: nil, type: nil, sort: nil)
    @project, @member, @folder = project, member, folder
    @access = Access.new(member)
    @type = type.presence_in(TYPES) || "all"
    @sort = sort.presence_in(SORTS) || "manual"
  end

  def folders
    @folders ||= @type == "all" && !client? ? @project.folders.where(parent: @folder).ordered.includes(:children).to_a : []
  end

  # Lists items from every folder: a client's view, or one type at the top.
  def everywhere?
    client? || (@folder.nil? && @type != "all")
  end

  def items
    @items ||= sorted(docs + files + links)
  end

  def empty?
    folders.empty? && items.empty?
  end

  def docs
    return [] unless @type.in?(%w[ all docs ])

    in_place(@access.readable(@project.notes).not_trashed)
      .includes({ author: :owned_by }, :rich_text_body, :comments).to_a
  end

  def files
    return [] unless @type.in?(%w[ all files ])

    in_place(shown(@project.project_files.not_trashed)).includes({ uploaded_by: :owned_by }, :comments, file_attachment: :blob).to_a
  end

  def links
    return [] unless @type.in?(%w[ all links ])

    in_place(shown(@project.project_links.not_trashed)).includes({ created_by: :owned_by }, :comments).to_a
  end

  # The folders from the top down to this one.
  def trail
    @folder ? @folder.ancestors + [ @folder ] : []
  end

  def self.key_for(record)
    "#{KEY_MODELS.key(record.class.name)}-#{record.id}"
  end

  # The doc, file or link a key names in this project, or nil.
  def self.find_item(project, key, access)
    kind, id = key.to_s.split("-", 2)
    model = KEY_MODELS[kind]
    return unless model && id.to_s.match?(/\A\d+\z/)

    scope = model == "Note" ? access.readable(project.notes).published : model.constantize.not_trashed.where(project: project)
    scope.find_by(id: id)
  end

  # The place after everything already in a folder, across docs, files and links.
  def self.next_position(project, folder)
    [ project.notes.published.where(folder: folder), project.project_files.not_trashed.where(folder: folder),
      project.project_links.not_trashed.where(folder: folder) ].map { |scope| scope.maximum(:position) || -1 }.max + 1
  end

  # Puts the docs, files and links of one folder in the order of keys, each
  # given positions 0..n-1 by where it stands. Every key must name an item in
  # that folder the member may change; anything else is refused whole.
  def self.reorder!(project:, folder:, keys:, by:)
    access = Access.new(by)
    access.change!(folder || project)
    items = Array(keys).first(1_000).map { |key| find_item(project, key, access) }
    raise NotAllowed, "that is not in this folder" if items.any? { |item| item.nil? || item.folder_id != folder&.id }

    ActiveRecord::Base.transaction do
      items.each { |item| access.change!(item) }
      items.each_with_index { |item, index| item.update_column(:position, index) unless item.position == index }
    end
  end

  # Puts the folders inside parent in the order of ids.
  def self.reorder_folders!(project:, parent:, ids:, by:)
    access = Access.new(by)
    access.change!(parent || project)
    folders = Array(ids).first(1_000).map { |id| project.folders.find_by(id: id) }
    raise NotAllowed, "that is not in this folder" if folders.any? { |f| f.nil? || f.parent_id != parent&.id }

    ActiveRecord::Base.transaction do
      folders.each_with_index { |f, index| f.update_column(:position, index) unless f.position == index }
    end
  end

  private
    def client?
      @access.client_on?(@project)
    end

    def in_place(scope)
      everywhere? ? scope : scope.where(folder: @folder)
    end

    # Files and links a client may see; everything for the team.
    def shown(scope)
      client? ? scope.where(visible_to_clients: true) : scope
    end

    # A draft has no place in the order yet: it comes after everything else.
    def sorted(list)
      case @sort
      when "newest" then list.sort_by { |item| [ -item.created_at.to_f, item.id ] }
      when "title" then list.sort_by { |item| [ item.title.downcase, item.id ] }
      else list.sort_by { |item| [ item.try(:draft?) ? 1 : 0, item.position || 0, item.created_at.to_f, item.id ] }
      end
    end
end
