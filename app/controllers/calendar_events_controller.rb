# CRUD for CalendarEvents within a project. All writes go through model methods
# that enforce Access#change!.
class CalendarEventsController < ApplicationController
  include ProjectScoped

  before_action :set_calendar_event, only: %i[ show edit update destroy ]

  def index
    redirect_to project_calendar_path(@project)
  end

  def show
    @attendees = @calendar_event.attendees.includes(:owned_by).by_name
  end

  def new
    access.change!(@project)
    default_date = parse_date_param(params[:date]) || Date.current
    default_start = Time.zone.local(default_date.year, default_date.month, default_date.day, 9, 0)
    @calendar_event = @project.calendar_events.new(
      starts_at: default_start,
      ends_at: default_start + 1.hour,
      recurrence_rule: "none"
    )
    @assignable_members = @calendar_event.assignable_members
  end

  def create
    @calendar_event = CalendarEvent.schedule(project: @project, by: Current.member, **event_params)
    if @calendar_event.persisted?
      redirect_to project_calendar_event_path(@project, @calendar_event), notice: "Event created.", status: :see_other
    else
      @assignable_members = @calendar_event.assignable_members
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@calendar_event)
    @assignable_members = @calendar_event.assignable_members
  end

  def update
    if @calendar_event.revise(by: Current.member, **event_params)
      redirect_to project_calendar_event_path(@project, @calendar_event), notice: "Event saved.", status: :see_other
    else
      @assignable_members = @calendar_event.assignable_members
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @calendar_event.remove(by: Current.member)
    redirect_to project_calendar_path(@project), notice: "Event deleted.", status: :see_other
  end

  private
    def set_calendar_event
      @calendar_event = @project.calendar_events.find(params[:id])
    end

    def event_params
      permitted = params.expect(
        calendar_event: [
          :title, :description, :starts_at, :ends_at, :all_day,
          :location, :url, :recurrence_rule, :recurrence_until,
          { attendee_ids: [] }
        ]
      )
      permitted.to_h.symbolize_keys
    end

    def parse_date_param(value)
      return if value.blank?

      Date.iso8601(value.to_s)
    rescue ArgumentError, Date::Error
      nil
    end
end
