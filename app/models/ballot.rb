# One human member's ballot on a Vote: approve, discuss, or block, with an
# optional short note.
class Ballot < ApplicationRecord
  CHOICES = %w[ approve discuss block ].freeze
  CHOICE_LABELS = {
    "approve" => "Approve",
    "discuss" => "Discuss",
    "block" => "Block"
  }.freeze

  belongs_to :vote
  include TrashGuarded
  trash_guarded :votable
  belongs_to :member

  delegate :project, :votable, to: :vote

  normalizes :note, with: ->(text) { text.to_s.squish.presence }

  validates :choice, inclusion: { in: CHOICES }
  validates :member_id, uniqueness: { scope: :vote_id }
  validates :note, length: { maximum: 280 }, allow_nil: true
  validate :member_must_be_active_person_on_project

  def choice_label
    CHOICE_LABELS.fetch(choice, choice.humanize)
  end

  private
    def member_must_be_active_person_on_project
      return unless member && vote&.votable

      errors.add(:member, "must be a person") unless member.person?
      errors.add(:member, "cannot vote on this item") unless Access.new(member).change?(vote.votable)
    end
end
