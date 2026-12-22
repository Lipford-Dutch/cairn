# What a project's clients may read in its history (Event#seen_by?). A card's
# history opens to them with the card, so what happened while it was hidden,
# or in another project, is checked: a column it moved to must hold a card
# shown to clients, a step must still be on it, and whoever did it or was
# given it must be on the project (the install's owner always is). Access
# keeps one per project, so a page of events looks this up once.
class Event::ClientSight
  def initialize(project)
    @project = project
  end

  def show?(event)
    [ event.actor, event.assignee ].compact.all? { |member| member.owner? || people.include?(member.id) } && detail?(event)
  end

  private
    def detail?(event)
      return true if event.detail.nil? || !event.eventable.is_a?(Card)

      case event.action
      when "moved"
        columns.include?(event.detail)
      when "assigned", "completed_step"
        event.eventable.steps.any? { |step| Event.short(step.title) == event.detail }
      else
        true
      end
    end

    # As a move names them, alone or after their board.
    def columns
      @columns ||= begin
        shown = Card.in_project(@project).not_trashed.where(visible_to_clients: true).select(:column_id)
        Column.where(id: shown).includes(:board).flat_map { |column| [ column.name, "#{column.board.name} · #{column.name}" ] }
          .to_set { |name| Event.short(name) }
      end
    end

    def people
      @people ||= Membership.where(project_id: @project.id).pluck(:member_id).to_set
    end
end
