# Decides, for an event or a mention, who is told and what they are told
# (M10). The one place for the rules:
# - you were given a card, step or to-do ("assigned" events);
# - you were @mentioned (Mention rows);
# - someone commented on something you are assigned to or wrote ("commented"
#   events), unless the comment mentions you, which is told as a mention;
# - work you asked an agent for finished or failed ("work_finished" and
#   "work_failed" events, M9; whoever asked is on the work request). Cancelled
#   work tells no one.
# Nobody is told about their own action, agents are never told (only people
# are), removed members are not, and nobody is told about what Access says
# they cannot see. How each person hears (push, email or neither) is their
# NotificationPreference; Notification.deliver sends it, and asks Access
# again just before each push and email goes out.
class Notifier
  # Recipients and what to tell them, one per member.
  Notice = Data.define(:member, :kind, :subject, :title, :body, :path)

  EVENT_ACTIONS = %w[ assigned commented work_finished work_failed ].freeze

  def self.concerns?(source)
    source.is_a?(Mention) || EVENT_ACTIONS.include?(source.action)
  end

  def self.published_notices(message, recipients:, actor:)
    return [] if message.draft?

    actor_name = actor&.display_name || "Someone"
    path = Rails.application.routes.url_helpers.polymorphic_path([ message.project, message ])
    body = "#{actor_name} posted a message"
    Array(recipients).uniq(&:id).filter_map do |member|
      next unless member.person? && member.active? && member != actor && Access.new(member).see?(message)

      Notice.new(member: member, kind: "posted", subject: message, title: message.title, body: body, path: path)
    end
  end

  def self.notify_published(message, recipients:, actor:)
    published_notices(message, recipients: recipients, actor: actor).each do |notice|
      Notification.deliver(notice, actor: actor)
    end
  end

  def self.check_in_notices(check_in, asked_on:)
    path = Rails.application.routes.url_helpers.project_check_in_path(check_in.project, check_in)
    body = "Time to answer for #{asked_on.iso8601}"
    check_in.active_participants.filter_map do |member|
      next unless member.person? && member.active? && Access.new(member).see?(check_in)

      Notice.new(member: member, kind: "check_in", subject: check_in, title: check_in.question, body: body, path: path)
    end
  end

  def self.notify_check_in(check_in, asked_on:)
    check_in_notices(check_in, asked_on: asked_on).each do |notice|
      Notification.deliver(notice, actor: nil)
    end
  end

  def initialize(source)
    @source = source
  end

  def notices
    candidates.uniq { |notice| notice.member.id }.select { |notice| tell?(notice.member) }
  end

  def notify
    notices.each do |notice|
      Notification.deliver(notice, actor: actor)
    end
  end

  private
    attr_reader :source

    def actor
      source.is_a?(Mention) ? source.mentioned_by : source.actor
    end

    # What the member would open: the item, or the comment on it.
    def subject
      @subject ||= source.is_a?(Mention) ? source.source : (comment || source.eventable)
    end

    def tell?(member)
      member.person? && member.active? && member != actor && Access.new(member).see?(subject)
    end

    def candidates
      return mention_notices if source.is_a?(Mention)

      case source.action
      when "assigned" then assigned_notices
      when "commented" then comment_notices
      when "work_finished", "work_failed" then work_notices
      else []
      end
    end

    def assigned_notices
      return [] unless source.assignee

      body = source.detail ? "#{actor_name} gave you the step “#{source.detail}”" : "#{actor_name} assigned this #{kind_name(item)} to you"
      [ notice(source.assignee, :assigned, body) ]
    end

    def mention_notices
      text = source.source.is_a?(Comment) ? "#{actor_name} mentioned you in a comment" : "#{actor_name} mentioned you in this #{kind_name(item)}"
      [ notice(source.member, :mentioned, text) ]
    end

    def comment_notices
      mentioned = comment ? comment.mentions.pluck(:member_id) : []
      muted = Subscription.where(subscribable: item, subscribed: false).pluck(:member_id)
      subscribed = Member.where(id: Subscription.where(subscribable: item, subscribed: true).select(:member_id)).to_a
      people = (assignees_of(item) + [ writer_of(item) ] + commenters_of(item) + published_recipients_of(item) + subscribed)
        .compact.uniq(&:id)
        .reject { |member| mentioned.include?(member.id) || muted.include?(member.id) }
      body = [ "#{actor_name} commented", source.detail ].compact.join(": ")
      people.map { |member| notice(member, :commented, body) }
    end

    def work_notices
      request = source.work_request
      return [] unless request

      body = if source.action == "work_finished"
        "#{actor_name} finished the work you asked for"
      else
        [ "#{actor_name} could not finish the work you asked for", source.detail ].compact.join(": ")
      end
      [ notice(request.requested_by, :work, body) ]
    end

    def notice(member, kind, body)
      Notice.new(member: member, kind: kind.to_s, subject: subject, title: item.title, body: body.truncate(200), path: path)
    end

    # The item the event or mention is on: a card, to-do, message or note.
    def item
      subject.is_a?(Comment) ? subject.commentable : subject
    end

    # The comment a "commented" event records: the newest by its author on
    # the item, written in the same transaction as the event.
    def comment
      return if source.is_a?(Mention) || source.action != "commented"

      @comment = source.eventable.comments.where(author_id: source.actor_id).where(created_at: ..source.created_at)
        .reorder(id: :desc).first unless defined?(@comment)
      @comment
    end

    def assignees_of(item)
      list = item.respond_to?(:assignees) ? item.assignees.to_a : []
      list += Member.where(id: item.steps.where(completed_at: nil).select(:assignee_id)).to_a if item.is_a?(Card)
      list
    end

    def writer_of(item)
      item.respond_to?(:author) ? item.author : item.created_by
    end

    def commenters_of(item)
      return [] unless item.respond_to?(:comments)

      Member.where(id: item.comments.select(:author_id)).to_a
    end

    def published_recipients_of(item)
      return [] unless item.is_a?(Message)

      Member.where(id: Notification.where(subject: item, kind: "posted").select(:member_id)).to_a
    end

    def path
      helpers = Rails.application.routes.url_helpers
      anchor = ActionView::RecordIdentifier.dom_id(subject) if subject.is_a?(Comment)
      if item.is_a?(CheckInAnswer)
        helpers.project_check_in_path(item.project, item.check_in, anchor: anchor || ActionView::RecordIdentifier.dom_id(item))
      else
        helpers.polymorphic_path([ item.project, item ], anchor: anchor)
      end
    end

    def actor_name
      actor&.display_name || "Someone"
    end

    def kind_name(item)
      ActivityHelper::KIND_NAMES.fetch(item.class.name)
    end
end
