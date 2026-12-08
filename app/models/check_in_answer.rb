# One member's answer to a CheckIn for a given asked_on date. Supports formatted
# text (cleaned via FormattedText), comments, reactions, and full-text search.
class CheckInAnswer < ApplicationRecord
  MAX_LENGTH = 50_000

  include FormattedText
  include Commentable
  include Reactable
  include Searchable

  belongs_to :check_in
  belongs_to :member

  delegate :project, to: :check_in
  has_formatted_text :body, max: MAX_LENGTH

  validates :asked_on, presence: true
  validates :member_id, uniqueness: { scope: %i[ check_in_id asked_on ] }
  validate :body_present

  scope :in_project, ->(project) { joins(:check_in).where(check_ins: { project_id: project.id }) }
  scope :chronological_digest, -> { order(asked_on: :desc, created_at: :asc, id: :asc) }

  def title
    check_in.question
  end

  def author
    member
  end

  def revise(by:, body:)
    check_author!(by)
    self.body = body
    self.edited_by = by
    save
  end

  def remove(by:)
    check_author!(by)
    destroy!
  end

  def comments_stream
    [ check_in, :comments ]
  end

  private
    def check_author!(by)
      Access.new(by).change!(self)
      raise NotAllowed, "you can only edit your own answer" unless by == member
    end

    def body_present
      errors.add(:body, "can't be blank") if body.blank?
    end
end
