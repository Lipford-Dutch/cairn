# One line of a project's activity: a member (the actor) did something to an
# item (a card, to-do, message or note). Events are written by the models as
# the change is saved, inside its transaction, so a change made through the
# web, the HTTP API or a console all leave the same trail. The item's own
# concern (Card::Activity, Step::Activity, Todo::Activity, Writing::Activity,
# Comment::Activity) decides when. Read them through Activity, which asks
# Access about every item. Notifiable tells the members an event concerns
# (M10; see Notifier).
class Event < ApplicationRecord
  include Notifiable
  include Event::Outbound

  ACTIONS = %w[ created moved archived completed completed_step published commented assigned
    work_requested work_started work_finished work_failed work_cancelled
    updated reopened restored trashed recovered blocked unblocked ].freeze
  # For the pull feed (Event::Feed) only; the activity pages leave them out.
  FEED_ONLY = %w[ updated reopened restored trashed recovered ].freeze

  belongs_to :project
  belongs_to :actor, class_name: "Member", optional: true
  belongs_to :eventable, polymorphic: true
  # Set on the work_* actions (M9): the request, and through it who asked.
  belongs_to :work_request, optional: true
  # Whom an "assigned" event gave the item (or a step on it) to.
  belongs_to :assignee, class_name: "Member", optional: true
  # The other card of a "blocked" or "unblocked" event. Its title is read from
  # it, never kept in detail, so hiding the card hides the title too.
  belongs_to :blocker, class_name: "Card", optional: true
  # The token the actor acted through on the API or MCP, if one.
  belongs_to :token, class_name: "AccessToken", optional: true
  # The connected app (Link v1) a person there sent the item from, if one.
  belongs_to :link_connection, class_name: "Link::Connection", optional: true

  validates :action, inclusion: { in: ACTIONS }

  scope :newest_first, -> { order(id: :desc) }
  scope :for_people, -> { where.not(action: FEED_ONLY) }

  # Records that by (a member, or nil when unknown) did action to item.
  # detail is a short note: the column a card moved to, a step's title, the
  # start of a comment. assignee is whom an "assigned" event names, blocker
  # the card a "blocked" or "unblocked" one names.
  def self.record(action, item:, by:, detail: nil, work_request: nil, assignee: nil, blocker: nil)
    create!(project: item.project, actor: by, action: action.to_s, eventable: item, work_request: work_request, assignee: assignee, blocker: blocker,
      detail: short(detail).presence, token: token_of(by))
  end

  # May the reader see everything the event names? One about two cards is
  # shown only to someone who may see both, one about an agent's work only to
  # the team, and one whose detail names what a client's pages do not is not
  # for a client.
  def seen_by?(access)
    return false if work_request_id && !access.team_on?(project)
    return false if access.client_on?(project) && !detail_for_clients?

    access.see?(eventable) && (blocker_id.nil? || access.see?(blocker))
  end

  # The name of the personal token a person acted through, or of the
  # connected chat an item was sent from, shown beside them ("via n8n",
  # "via Techat"); nil when they acted themselves, or an agent did.
  def via
    token&.personal? ? token.name : link_connection&.name
  end

  # As kept in detail.
  def self.short(text)
    text.to_s.squish.truncate(160)
  end

  def self.token_of(by)
    token = Current.access_token
    token if token && by && token.member_id == by.id
  end
  private_class_method :token_of

  private
    # The history of a card opens to clients with the card, so what happened
    # while it was hidden is checked: a column it moved to must hold a card
    # shown to clients, a step must still be on it.
    def detail_for_clients?
      return true if detail.nil? || !eventable.is_a?(Card)

      case action
      when "moved"
        shown = Card.in_project(project).not_trashed.where(visible_to_clients: true).includes(column: :board).map(&:column).uniq
        shown.any? { |column| [ column.name, "#{column.board.name} · #{column.name}" ].any? { |name| self.class.short(name) == detail } }
      when "assigned", "completed_step"
        eventable.steps.any? { |step| self.class.short(step.title) == detail }
      else
        true
      end
    end
end
