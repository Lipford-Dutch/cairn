# A member's private scratchpad note (v0.2): plain text that no one else sees,
# not even the install's owner. It can be promoted into a project, as a note
# or as a card on one of its boards, where the member may change that project.
class PersonalNote < ApplicationRecord
  MAX_LENGTH = Writing::MAX_LENGTH
  PROMOTE_AS = %w[ note card ].freeze

  belongs_to :member

  normalizes :title, with: ->(title) { title.squish }
  normalizes :body, with: ->(body) { body.gsub("\r\n", "\n").strip.presence }

  validates :title, presence: true, length: { maximum: 200 }
  validates :body, length: { maximum: MAX_LENGTH }

  scope :pinned_first, -> { order(pinned: :desc, updated_at: :desc, id: :desc) }

  # Makes a project note (published) or a card (at the bottom of the board's
  # first column) from this note, as its member. Access decides: the project
  # must be one they can change. Returns the new note or card, unsaved with
  # errors when it is invalid. The personal note is kept.
  def promote!(project:, as:, board: nil)
    raise ArgumentError, "promote as a note or a card" unless PROMOTE_AS.include?(as)

    Access.new(member).change!(project)
    if as == "note"
      Note.write(project: project, by: member, title: title, body: body_html)
    else
      board ||= Board.where(project: project).order(:id).first
      raise NotAllowed, "that project has no board" unless board&.project_id == project.id

      column = board.columns.first
      card = column.add_card(by: member, title: title.truncate(200))
      card.revise(by: member, description: body_html) if card.persisted? && body.present?
      card
    end
  end

  # The plain text as formatted text: escaped, one paragraph per blank-line
  # break, line breaks kept.
  def body_html
    return if body.blank?

    body.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", "<br>")}</p>" }.join
  end
end
