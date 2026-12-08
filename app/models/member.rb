# Someone who can act in Cairn: a person, or an agent that belongs to a person
# (see Member::Agency). Both share this table, told apart by kind. The first person is the owner, who brings in
# everyone else by invitation. Removing a member keeps the row so their work
# stays attributed; they can no longer sign in.
class Member < ApplicationRecord
  include Member::Removal, Member::Notifications, Member::PersonalTools
  # Members can be @mentioned in formatted text (see FormattedText).
  include ActionText::Attachable

  # Raised when someone tries to set up an install that already has an owner.
  class AlreadySetUp < StandardError; end

  has_secure_password
  # After has_secure_password, whose password check it lifts for agents.
  include Member::Agency
  include Member::Work
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :pins, dependent: :destroy
  has_many :calendar_feeds, dependent: :destroy

  enum :kind, { person: "person", agent: "agent" }, default: "person", validate: true

  normalizes :name, with: ->(name) { name.squish }
  normalizes :email_address, with: ->(email) { email.strip.downcase }

  validates :name, presence: true, length: { maximum: 100 }
  validates :email_address, presence: true, uniqueness: true, if: :person?,
    format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 255 }
  validates :password, length: { minimum: 8 }, allow_nil: true

  scope :active, -> { where(removed_at: nil) }
  scope :by_name, -> { order(:name, :id) }

  # How a mention of this member is shown, in the editor and on the page.
  def to_attachable_partial_path
    "members/mention"
  end

  def to_trix_content_attachment_partial_path
    "members/mention"
  end

  def attachable_plain_text_representation(caption = nil)
    "@#{name}"
  end

  # True on a new install, before anyone exists.
  def self.first_run?
    !exists?
  end

  # Creates the owner on a new install. Refuses once anyone exists.
  def self.create_owner!(attributes)
    transaction do
      raise AlreadySetUp, "Cairn already has an owner" unless first_run?
      create!(attributes.merge(owner: true))
    end
  end

  # Adds a person from the command line: the owner on a new install, else a member.
  def self.add!(attributes)
    transaction { create!(attributes.merge(owner: first_run?)) }
  end

  # The active member with this email and password, or nil.
  def self.sign_in(email_address:, password:)
    active.authenticate_by(email_address: email_address, password: password)
  end

  # Changes the password after checking the current one, and signs out every
  # other session. Returns false with errors when it is refused.
  def change_password(current:, password:, password_confirmation:, keep: nil)
    changed = update(password_challenge: current.to_s, password: password,
      password_confirmation: password_confirmation)
    sessions.where.not(id: keep&.id).destroy_all if changed
    changed
  end
end
