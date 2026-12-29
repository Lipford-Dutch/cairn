# A partnership decision on a card or message: tracks a quorum of human
# approvals, plus discuss and block ballots. Any project member (including an
# agent) may read a vote; active human members who can change the item open,
# close, and cast ballots on it.
class Vote < ApplicationRecord
  VOTABLE_TYPES = %w[ Card Message ].freeze

  belongs_to :project
  belongs_to :votable, polymorphic: true
  include TrashGuarded
  trash_guarded :votable
  belongs_to :created_by, class_name: "Member"
  has_many :ballots, -> { order(:created_at, :id) }, dependent: :destroy

  validates :votable_type, inclusion: { in: VOTABLE_TYPES }
  validates :votable_id, uniqueness: { scope: :votable_type }
  validates :quorum, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 100 }
  validate :project_matches_votable

  # Outbound webhooks (v0.4) hear when a vote is closed.
  after_update_commit :send_completed_to_webhooks, if: -> { saved_change_to_closed_at? && closed? }

  def self.open_for(votable, by:, quorum: nil)
    Access.new(by).change!(votable)
    raise NotAllowed, "only people can start a vote" unless by&.person?

    quorum = default_quorum(votable.project) if quorum.blank?
    vote = find_or_initialize_by(votable: votable)
    return vote if vote.persisted?

    vote.assign_attributes(project: votable.project, created_by: by, quorum: quorum)
    vote.save
    announce_votable(votable) if vote.persisted?
    vote
  end

  # Two approvals once the team has two people; clients do not vote.
  def self.default_quorum(project)
    people = Member.active.person.where(id: project.memberships.team.select(:member_id)).count
    people >= 2 ? 2 : 1
  end

  def self.announce_votable(votable)
    votable.board.announce_change if votable.is_a?(Card)
  end

  def cast_ballot(by:, choice:, note: nil)
    Access.new(by).change!(votable)
    raise NotAllowed, "only people can cast a ballot" unless by&.person?

    if closed?
      ballot = Ballot.new(vote: self, member: by, choice: choice, note: note)
      ballot.errors.add(:base, "This vote is closed")
      return ballot
    end

    ballot = ballots.find_or_initialize_by(member: by)
    ballot.assign_attributes(choice: choice, note: note)
    saved = ballot.save
    self.class.announce_votable(votable) if saved
    ballot
  end

  def withdraw_ballot(by:)
    Access.new(by).change!(votable)
    raise NotAllowed, "only people can withdraw a ballot" unless by&.person?
    return false if closed?

    ballot = ballots.find_by(member: by)
    return false unless ballot

    ballot.destroy!
    self.class.announce_votable(votable)
    true
  end

  def close!(by:)
    Access.new(by).change!(votable)
    raise NotAllowed, "only people can close a vote" unless by&.person?

    update!(closed_at: Time.current) unless closed?
    self.class.announce_votable(votable)
    self
  end

  def reopen!(by:)
    Access.new(by).change!(votable)
    raise NotAllowed, "only people can reopen a vote" unless by&.person?

    update!(closed_at: nil) if closed?
    self.class.announce_votable(votable)
    self
  end

  def closed?
    closed_at.present?
  end

  def open?
    !closed?
  end

  def approvals_count
    ballots.count { |ballot| ballot.choice == "approve" }
  end

  def discusses_count
    ballots.count { |ballot| ballot.choice == "discuss" }
  end

  def blocks_count
    ballots.count { |ballot| ballot.choice == "block" }
  end

  def approved?
    approvals_count >= quorum && blocks_count.zero?
  end

  def blocked?
    blocks_count.positive?
  end

  def status
    return :closed if closed?
    return :blocked if blocked?
    return :approved if approved?

    :open
  end

  def ballot_for(member)
    return nil unless member

    ballots.find { |ballot| ballot.member_id == member.id }
  end

  def summary_label
    "Vote #{approvals_count}/#{quorum}"
  end

  private
    def send_completed_to_webhooks
      return unless project.webhooks.active.exists?

      Webhook.dispatch(project, "vote.completed",
        item: { type: votable_type.underscore, id: votable_id, title: votable.try(:title) },
        vote: { approved: approved?, approvals: approvals_count, blocks: blocks_count, quorum: quorum })
    end

    def project_matches_votable
      return unless votable && project_id

      errors.add(:project, "must match the item's project") if votable.project.id != project_id
    end
end
