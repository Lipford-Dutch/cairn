# A card linked to a GitHub pull request or issue (v0.4). The link is kept in
# step by GitHub's signed webhook (GithubLink::Sync): its title, its state
# (open, merged, closed) and, for a pull request, whether its checks pass.
# When a linked pull request merges and the link completes its card (the
# default), the card moves to its board's finishing column.
class GithubLink < ApplicationRecord
  KINDS = %w[ pull_request issue ].freeze
  STATES = %w[ open merged closed ].freeze
  CI_STATUSES = %w[ passing failing pending ].freeze
  # https://github.com/OWNER/REPO/pull/52 or /issues/52, with anything after
  # the number (a tab, a query, a fragment) dropped.
  URL = %r{\Ahttps://github\.com/([A-Za-z0-9](?:[A-Za-z0-9-]{0,38}))/([A-Za-z0-9._-]{1,100})/(pull|issues)/(\d{1,9})(?:[/?#].*)?\z}

  belongs_to :card
  include TrashGuarded
  trash_guarded :card, on: %i[ create destroy ] # GitHub still keeps its state in step
  belongs_to :project

  normalizes :repo, with: ->(repo) { repo.to_s.strip }

  validates :kind, inclusion: { in: KINDS }
  validates :state, inclusion: { in: STATES }
  validates :ci_status, inclusion: { in: CI_STATUSES }, allow_nil: true
  validates :repo, presence: true, format: { with: %r{\A[A-Za-z0-9-]+/[A-Za-z0-9._-]+\z} }
  validates :number, numericality: { only_integer: true, greater_than: 0 }
  validates :url, format: { with: %r{\Ahttps://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+/(pull|issues)/\d+\z} }
  validates :title, length: { maximum: 300 }
  validates :number, uniqueness: { scope: [ :card_id, :repo ], message: "is already linked to this card" }
  validate :project_matches_card

  scope :for_repo, ->(repo) { where("lower(github_links.repo) = ?", repo.to_s.downcase) }

  # Links a card to the pull request or issue at url. Returns the link,
  # unsaved with errors when the address is not one.
  def self.add(card:, url:, by:)
    Access.new(by).change!(card)
    link = card.github_links.new(project: card.project)
    if (match = URL.match(url.to_s.strip))
      owner, name, kind, number = match.captures
      link.assign_attributes(repo: "#{owner}/#{name}", kind: kind == "pull" ? "pull_request" : "issue",
        number: number.to_i, url: "https://github.com/#{owner}/#{name}/#{kind}/#{number}")
    else
      link.url = url.to_s.strip
      link.errors.add(:url, "must be a GitHub pull request or issue, like https://github.com/owner/repo/pull/52")
      return link
    end
    card.board.announce_change if link.save
    link
  end

  def remove(by:)
    Access.new(by).change!(card)
    destroy!
    card.board.announce_change
  end

  def pull_request?
    kind == "pull_request"
  end

  # "#52 · Open · CI passing"
  def label
    [ "##{number}", state.capitalize, ("CI #{ci_status}" if ci_status) ].compact.join(" · ")
  end

  # Moves the linked card to its board's finishing column when this pull
  # request merged, unless it is already there, archived, in the trash, or
  # the link does not complete its card. Cairn acts, not a member: the event names no one.
  def complete_card!
    return false unless auto_complete? && pull_request? && state == "merged"

    card.reload
    return false if card.archived? || card.trashed?

    column = card.board.finishing_column
    return false if column.nil? || card.column_id == column.id

    card.transaction do
      card.place_in(column, position: Card.active.where(column_id: column.id).count, by: nil)
      Event.record(:moved, item: card, by: nil, detail: column.name)
    end
    true
  end

  private
    def project_matches_card
      errors.add(:project, "must be the card's project") if card && project_id && card.project.id != project_id
    end
end
