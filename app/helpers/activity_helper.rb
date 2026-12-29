# Links to items and the sentences of the activity feed, the assignments and
# the mentions pages (M7).
module ActivityHelper
  KIND_NAMES = { "Card" => "card", "Todo" => "to-do", "Message" => "message", "Note" => "note",
                 "Step" => "step", "CalendarEvent" => "event",
                 "CheckIn" => "check-in", "CheckInAnswer" => "check-in answer",
                 "ProjectFile" => "file", "ProjectLink" => "link" }.freeze

  # The page an item lives on: a step's is its card's, a comment's is its
  # item's, scrolled to the comment.
  def item_path_for(item)
    case item
    when Comment
      if item.commentable.is_a?(CheckInAnswer)
        project_check_in_path(item.project, item.commentable.check_in, anchor: dom_id(item))
      else
        polymorphic_path([ item.project, item.commentable ], anchor: dom_id(item))
      end
    when Step then project_card_path(item.project, item.card)
    when CheckInAnswer then project_check_in_path(item.project, item.check_in, anchor: dom_id(item))
    else polymorphic_path([ item.project, item ])
    end
  end

  def item_title(item)
    item.is_a?(Comment) ? item_title(item.commentable) : item.title
  end

  def item_kind(item)
    item.is_a?(Comment) ? "a comment on a #{item_kind(item.commentable)}" : KIND_NAMES.fetch(item.class.name)
  end

  # "Pat moved Pour the footing to Doing", the item linked unless trashed.
  # Of a trashed item only the title is shown, not what a comment on it said
  # nor what its steps are called.
  def event_sentence(event, actor: event.actor)
    item = event_item(event.eventable)
    kind = KIND_NAMES.fetch(event.eventable_type)
    detail = event.detail
    trashed = event.eventable.try(:trashed?)
    phrase =
      case event.action
      when "created" then safe_join([ "added the #{kind} ", item ])
      when "moved" then safe_join([ "moved ", item, " to #{detail}" ])
      when "archived" then safe_join([ "archived ", item ])
      when "completed" then safe_join([ "completed ", item ])
      when "completed_step" then safe_join([ trashed ? "ticked a step on " : "ticked “#{detail}” on ", item ])
      when "published" then safe_join([ event.eventable.is_a?(Message) ? "posted " : "published the note ", item ])
      when "commented" then safe_join([ "commented on ", item, (": “#{detail}”" if detail && !trashed) ].compact)
      when "work_requested" then safe_join([ "asked #{event.work_request&.agent&.name || "an agent"} to work on ", item ])
      when "work_started" then safe_join([ "started work on ", item ])
      when "work_finished" then safe_join([ "finished work on ", item ])
      when "work_failed" then safe_join([ "failed at work on ", item, (": #{detail}" if detail) ].compact)
      when "work_cancelled" then safe_join([ "cancelled work on ", item, (": #{detail}" if detail) ].compact)
      when "assigned" then assigned_phrase(event, item)
      when "blocked" then safe_join([ "marked ", item, " as blocked by ", event_item(event.blocker) ])
      when "unblocked" then safe_join([ "marked ", item, " as no longer blocked by ", event_item(event.blocker) ])
      end
    # A merged pull request moves its card (v0.4); there is no one to name.
    if event.action == "moved" && event.actor.nil?
      return safe_join([ item, " moved to #{detail} when its pull request merged" ])
    end
    # Cairn itself cancels work whose access was lost; there is no one to name.
    if event.action == "work_cancelled" && event.actor.nil?
      return safe_join([ "Work on ", item, " was cancelled", (": #{detail}" if detail) ].compact)
    end
    safe_join([ tag.strong(actor ? member_label(actor) : "Someone"), " ", phrase ])
  end

  def event_item(item)
    return link_to(item.title, item_path_for(item), class: "event__item") unless item.try(:trashed?)

    safe_join([ tag.span(item.title, class: "event__item event__item--trashed"), " ", tag.span("(in trash)", class: "muted") ])
  end

  # "assigned Pour the footing to Sam", or "gave Sam the step “Rebar” on ..."
  def assigned_phrase(event, item)
    name = event.assignee ? member_label(event.assignee) : "someone"
    if event.detail
      step = event.eventable.try(:trashed?) ? "a step" : "the step “#{event.detail}”"
      safe_join([ "gave #{name} #{step} on ", item ])
    else
      safe_join([ "assigned ", item, " to #{name}" ])
    end
  end

  def due_label(due_on)
    return unless due_on

    overdue = due_on < Date.current
    tag.span(overdue ? "Overdue · #{l(due_on, format: :cairn)}" : "Due #{l(due_on, format: :cairn)}",
      class: [ "due", ("due--overdue" if overdue) ])
  end
end
