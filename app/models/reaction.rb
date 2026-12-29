# A lightweight reaction (boost) on a message, note, card, comment, or a
# file or link in Docs & Files. Any
# active project member (including agents) who can see the item may react on a
# non-archived project, unless the item is in the trash.
class Reaction < ApplicationRecord
  EMOJIS = %w[ 👍 ✅ 👀 🎉 🚀 ❤️ ].freeze
  REACTABLE_TYPES = %w[ Card Message Note Comment CalendarEvent CheckInAnswer ProjectFile ProjectLink ].freeze

  belongs_to :project
  belongs_to :reactable, polymorphic: true
  include TrashGuarded
  trash_guarded :reactable
  belongs_to :member

  validates :reactable_type, inclusion: { in: REACTABLE_TYPES }
  validates :emoji, inclusion: { in: EMOJIS }
  validates :emoji, uniqueness: { scope: %i[ reactable_type reactable_id member_id ] }
  validate :project_matches_reactable

  # Toggles a reaction for by on reactable. Returns :added, :removed, or raises
  # NotAllowed / returns invalid Reaction.
  def self.toggle(reactable:, by:, emoji:)
    check_reacting!(reactable, by)
    existing = find_by(reactable: reactable, member: by, emoji: emoji)
    if existing
      existing.destroy!
      :removed
    else
      reaction = create(project: reactable.project, reactable: reactable, member: by, emoji: emoji)
      reaction.persisted? ? :added : reaction
    end
  end

  def self.remove(reactable:, by:, emoji:)
    check_reacting!(reactable, by)
    find_by(reactable: reactable, member: by, emoji: emoji)&.destroy!
    :removed
  end

  # A client (v0.4) reads and comments but does not react.
  def self.allowed?(reactable, by)
    access = Access.new(by)
    access.see?(reactable) && !access.in_trash?(reactable) && !reactable.project.archived? && !access.client_on?(reactable.project) && !by.read_only?
  end

  def self.check_reacting!(reactable, by)
    allowed?(reactable, by) or raise NotAllowed, "you cannot react to that"
  end

  private
    def project_matches_reactable
      return unless reactable && project_id

      errors.add(:project, "must match the item's project") if reactable.project.id != project_id
    end
end
