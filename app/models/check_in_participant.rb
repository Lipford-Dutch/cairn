# A member (person or coding agent) who participates in a project's CheckIn.
class CheckInParticipant < ApplicationRecord
  belongs_to :check_in
  belongs_to :member

  delegate :project, to: :check_in

  validates :member_id, uniqueness: { scope: :check_in_id }
  validate :member_on_project

  private
    def member_on_project
      return unless check_in && member

      unless member.active? && Access.new(member).see?(check_in.project)
        errors.add(:member, "must be an active member of this project")
      end
    end
end
