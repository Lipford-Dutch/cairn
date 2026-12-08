# The in-app inbox (v0.2): a member's notifications, newest first, filtered
# to all, mentions, or what agents did, and narrowed to what Access still lets
# them see.
#
#   Notification::Inbox.new(member, filter: "mentions").notifications
class Notification::Inbox
  FILTERS = %w[ all mentions agents ].freeze
  LIMIT = 100

  attr_reader :filter

  def initialize(member, filter: nil, limit: LIMIT)
    @member = member
    @filter = filter.is_a?(String) ? filter.presence_in(FILTERS) || "all" : "all"
    @limit = limit
  end

  def notifications
    @notifications ||= begin
      access = Access.new(@member)
      scope.recent.limit(@limit).includes(:subject, :actor).to_a.select { |notification| notification.visible_to?(access) }
    end
  end

  def unread?
    notifications.any? { |notification| !notification.read? }
  end

  private
    def scope
      base = Notification.where(member: @member)
      case filter
      when "mentions" then base.where(kind: "mentioned")
      when "agents" then base.left_joins(:actor).where("notifications.kind = 'work' OR members.kind = 'agent'")
      else base
      end
    end
end
