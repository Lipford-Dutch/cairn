# The in-app inbox (v0.2): a member's notifications, newest first, filtered
# to all, mentions, or what agents did, narrowed to what Access still lets
# them see, grouped by item, and paged past the first 100 with a cursor.
#
#   Notification::Inbox.new(member, filter: "mentions").entries
class Notification::Inbox
  Entry = Data.define(:latest, :notifications, :project) do
    def count
      notifications.size
    end

    def unread?
      notifications.any? { |notification| !notification.read? }
    end

    def read?
      !unread?
    end
  end

  FILTERS = %w[ all mentions agents ].freeze
  LIMIT = 100

  attr_reader :filter

  def initialize(member, filter: nil, limit: LIMIT, before: nil)
    @member = member
    @filter = filter.is_a?(String) ? filter.presence_in(FILTERS) || "all" : "all"
    @limit = limit
    @before = before
  end

  def notifications
    load_page unless defined?(@notifications)
    @notifications
  end

  def entries
    @entries ||= notifications.group_by { |notification| group_key(notification) }.map do |_key, group|
      latest = group.first
      Entry.new(latest: latest, notifications: group, project: latest.project)
    end
  end

  def older
    load_page unless defined?(@notifications)
    @older
  end

  def unread?
    notifications.any? { |notification| !notification.read? }
  end

  private
    def load_page
      access = Access.new(@member)
      query = scope.recent
      query = query.where(id: ...@before.to_i) if @before.present? && @before.respond_to?(:to_i)
      raw = query.limit(@limit + 1).includes(:subject, :actor).to_a
      if raw.size > @limit
        raw = raw.first(@limit)
        @older = raw.last.id
      else
        @older = nil
      end
      Notification.preload_subjects(raw)
      @notifications = raw.select { |notification| notification.visible_to?(access) }
    end

    def group_key(notification)
      if (item = notification.item)
        [ item.class.name, item.id ]
      else
        [ "Notification", notification.id ]
      end
    end

    def scope
      base = Notification.where(member: @member)
      case filter
      when "mentions" then base.where(kind: "mentioned")
      when "agents" then base.left_joins(:actor).where("notifications.kind = 'work' OR members.kind = 'agent'")
      else base
      end
    end
end
