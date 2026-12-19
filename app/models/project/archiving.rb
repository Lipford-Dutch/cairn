# An archived project leaves the main list and is read-only until restored.
module Project::Archiving
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(archived_at: nil) }
    scope :archived, -> { where.not(archived_at: nil) }
  end

  def archived?
    archived_at.present?
  end

  def archive!(by:)
    Access.new(by).change!(self)
    transaction do
      update!(archived_at: Time.current)
      Link::Outbox.project_archived(self, by: by)
    end
  end

  def restore!(by:)
    raise NotAllowed, "you cannot restore this project" unless Access.new(by).restore?(self)
    transaction do
      update!(archived_at: nil)
      Link::Outbox.project_archived(self, by: by)
    end
  end
end
