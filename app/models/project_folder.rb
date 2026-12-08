# A folder that groups projects on the projects page. Folders belong to the
# install, not to a project: anyone who may start a project may make one, and
# its maker or the install's owner renames or deletes it. Deleting a folder
# only takes its projects out of it. Who may do what is decided by Access.
class ProjectFolder < ApplicationRecord
  belongs_to :created_by, class_name: "Member"
  has_many :projects, dependent: :nullify

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 80 }

  scope :ordered, -> { order(:position, Arel.sql("lower(project_folders.name)"), :id) }

  def self.make(by:, name:)
    raise NotAllowed, "you cannot make a folder" unless Access.new(by).create_folder?

    create(name: name, created_by: by, position: (maximum(:position) || 0) + 1)
  end

  # Renames the folder. Returns false with errors when invalid.
  def rename(by:, name:)
    Access.new(by).manage_folder!(self)
    update(name: name)
  end

  # Deletes the folder; its projects stay, out of any folder.
  def remove(by:)
    Access.new(by).manage_folder!(self)
    destroy!
  end
end
