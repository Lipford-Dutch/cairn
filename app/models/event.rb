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
    work_requested work_started work_finished work_failed work_cancelled ].freeze

  belongs_to :project
  belongs_to :actor, class_name: "Member", optional: true
  belongs_to :eventable, polymorphic: true
  # Set on the work_* actions (M9): the request, and through it who asked.
  belongs_to :work_request, optional: true
  # Whom an "assigned" event gave the item (or a step on it) to.
  belongs_to :assignee, class_name: "Member", optional: true

  validates :action, inclusion: { in: ACTIONS }

  scope :newest_first, -> { order(id: :desc) }

  # Records that by (a member, or nil when unknown) did action to item.
  # detail is a short note: the column a card moved to, a step's title, the
  # start of a comment. assignee is whom an "assigned" event names.
  def self.record(action, item:, by:, detail: nil, work_request: nil, assignee: nil)
    create!(project: item.project, actor: by, action: action.to_s, eventable: item, work_request: work_request, assignee: assignee,
      detail: detail.to_s.squish.truncate(160).presence)
  end
end
