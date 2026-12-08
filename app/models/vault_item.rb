# What a doc (a note), a file and a link share in a project's Docs & Files
# (v0.3): a place in a folder of the same project, or at the top, and an
# order its members choose there.
module VaultItem
  extend ActiveSupport::Concern

  included do
    belongs_to :folder, optional: true
    validate :folder_in_project
  end

  # Moves it into a folder of its project, or to the top when folder is nil,
  # at the end of what is there.
  def move_to_folder!(folder, by:)
    Access.new(by).change!(self)
    raise NotAllowed, "that folder is in another project" if folder && folder.project_id != project_id
    return true if folder_id == folder&.id

    self.folder = folder
    self.position = Vault.next_position(project, folder)
    save!
  end

  private
    def folder_in_project
      errors.add(:folder, "must be in the same project") if folder && folder.project_id != project_id
    end
end
