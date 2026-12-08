# A folder in a project's Docs & Files (v0.3). Folders nest: a folder may sit
# in another folder of the same project, but never inside itself or one of
# its own folders. Docs (notes), files and links sit in a folder or at the
# top. A folder is deleted only once it is empty, so nothing inside is lost
# by accident. Who may see or change one is Access's question, as for any
# record that answers #project.
class Folder < ApplicationRecord
  # How deep folders may nest, counting the top-level folder as 1.
  MAX_DEPTH = 8

  belongs_to :project
  belongs_to :parent, class_name: "Folder", optional: true
  belongs_to :created_by, class_name: "Member"
  has_many :children, -> { order(:position, :id) }, class_name: "Folder", foreign_key: :parent_id,
    inverse_of: :parent, dependent: :restrict_with_error
  has_many :notes, dependent: :restrict_with_error
  has_many :project_files, dependent: :restrict_with_error
  has_many :project_links, dependent: :restrict_with_error

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 100 }
  validate :parent_in_project, :parent_not_inside_itself, :not_too_deep

  scope :ordered, -> { order(:position, :id) }
  scope :at_top, -> { where(parent_id: nil) }

  # Makes a folder in a project, inside parent when given. Returns it,
  # unsaved with errors when invalid.
  def self.make(project:, by:, name:, parent: nil)
    Access.new(by).change!(project)
    folder = new(project: project, parent: parent, created_by: by, name: name)
    folder.position = next_position(project, parent)
    folder.save
    folder
  end

  def self.next_position(project, parent)
    (project.folders.where(parent: parent).maximum(:position) || -1) + 1
  end

  def rename(by:, name:)
    Access.new(by).change!(self)
    update(name: name)
  end

  # Moves the folder, and everything in it, into another folder of the
  # project, or to the top when parent is nil.
  def move_to!(parent, by:)
    Access.new(by).change!(self)
    raise NotAllowed, "that folder is in another project" if parent && parent.project_id != project_id

    self.parent = parent
    self.position = Folder.next_position(project, parent) if parent_id_changed?
    save
  end

  # Deletes the folder when it is empty. Returns false with errors otherwise.
  def remove(by:)
    Access.new(by).change!(self)
    destroy
  end

  # The folders above this one, from the top down.
  def ancestors
    chain = []
    folder = parent
    while folder && chain.size < MAX_DEPTH * 2
      chain.unshift(folder)
      folder = folder.parent
    end
    chain
  end

  def depth
    ancestors.size + 1
  end

  # How many things are directly inside: folders, published docs, files and links.
  def item_count
    children.size + notes.published.count + project_files.count + project_links.count
  end

  def title
    name
  end

  private
    def parent_in_project
      errors.add(:parent, "must be a folder in the same project") if parent && parent.project_id != project_id
    end

    # The new parent may not be this folder or any folder inside it: walking
    # up from the parent must never reach this folder.
    def parent_not_inside_itself
      return unless parent && persisted?

      folder = parent
      seen = 0
      while folder
        if folder.id == id
          errors.add(:parent, "cannot be the folder itself or a folder inside it")
          return
        end
        folder = folder.parent
        seen += 1
        break if seen > MAX_DEPTH * 2
      end
    end

    def not_too_deep
      return unless parent

      below = persisted? ? deepest_below : 0
      errors.add(:parent, "is too deep (folders nest at most #{MAX_DEPTH} levels)") if parent.depth + 1 + below > MAX_DEPTH
    end

    # How many levels of folders sit under this one.
    def deepest_below
      levels = 0
      ids = [ id ]
      while ids.any? && levels <= MAX_DEPTH
        ids = Folder.where(parent_id: ids).pluck(:id)
        levels += 1 if ids.any?
      end
      levels
    end
end
