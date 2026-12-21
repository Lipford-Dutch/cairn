# Automatic Check-ins on a project: recurring questions for people and agents.
class CheckInsController < ApplicationController
  include ProjectScoped

  # Rounds of answers shown at once; "Earlier" shows the ones before.
  ROUNDS = 8

  before_action :set_check_in, only: %i[ show edit update destroy pause resume ]

  def index
    @check_ins = @project.check_ins.ordered.includes({ participants: :owned_by }, :answers)
  end

  def show
    @current_asked_on = @check_in.current_asked_on
    @unanswered = @check_in.unanswered_by?(Current.member)
    @my_current_answer = @check_in.answers.find_by(member: Current.member, asked_on: @current_asked_on)
    dates = @check_in.answers.distinct.order(asked_on: :desc)
    @before = before_param
    dates = dates.where(asked_on: ...@before) if @before
    round_dates = dates.limit(ROUNDS + 1).pluck(:asked_on)
    @earlier = round_dates[ROUNDS - 1] if round_dates.size > ROUNDS
    @answers = @check_in.answers.where(asked_on: round_dates.first(ROUNDS)).chronological_digest
      .includes({ member: :owned_by }, { reactions: :member }, rich_text_body: { embeds_attachments: :blob })
      .to_a
    Attachables.preload(@answers)
    @answers_by_date = @answers.group_by(&:asked_on)
    @participants = @check_in.active_participants
  end

  def new
    access.change!(@project)
    @check_in = @project.check_ins.new(frequency: "weekly", days_of_week: "1", ask_time: "09:00", timezone: CheckIn.default_timezone)
    @project_members = eligible_members
    @selected_participant_ids = @project_members.map(&:id)
  end

  def create
    @check_in = CheckIn.start(project: @project, by: Current.member, **check_in_attributes, participant_ids: participant_ids_param)
    if @check_in.persisted?
      redirect_to project_check_in_path(@project, @check_in), notice: "Check-in created.", status: :see_other
    else
      @project_members = eligible_members
      @selected_participant_ids = participant_ids_param.map(&:to_i)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@check_in)
    @project_members = eligible_members
    @selected_participant_ids = @check_in.check_in_participants.pluck(:member_id)
  end

  def update
    if @check_in.revise(by: Current.member, **check_in_attributes, participant_ids: participant_ids_param)
      redirect_to project_check_in_path(@project, @check_in), notice: "Check-in updated.", status: :see_other
    else
      @project_members = eligible_members
      @selected_participant_ids = participant_ids_param.map(&:to_i)
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @check_in.remove(by: Current.member)
    redirect_to project_check_ins_path(@project), notice: "Check-in deleted.", status: :see_other
  end

  def pause
    @check_in.pause!(by: Current.member)
    redirect_to project_check_in_path(@project, @check_in), notice: "Check-in paused.", status: :see_other
  end

  def resume
    @check_in.resume!(by: Current.member)
    redirect_to project_check_in_path(@project, @check_in), notice: "Check-in resumed.", status: :see_other
  end

  private
    def set_check_in
      @check_in = @project.check_ins.find(params[:id])
    end

    # The round to show answers before ("Earlier"), or nil for the latest.
    def before_param
      Date.iso8601(params[:before]) if params[:before].is_a?(String)
    rescue Date::Error
      nil
    end

    def eligible_members
      @project.members.active.includes(:owned_by).by_name.select { |member| Access.new(member).see?(@project) }
    end

    def check_in_params
      params.expect(check_in: [ :question, :frequency, :ask_time, :timezone, :day_of_month, { days_of_week: [], participant_ids: [] } ])
    end

    def check_in_attributes
      permitted = check_in_params
      days = Array(permitted[:days_of_week]).reject(&:blank?)
      {
        question: permitted[:question],
        frequency: permitted[:frequency],
        days_of_week: days.any? ? days.join(",") : "",
        ask_time: permitted[:ask_time],
        timezone: permitted[:timezone],
        day_of_month: permitted[:day_of_month]
      }
    end

    def participant_ids_param
      Array(check_in_params[:participant_ids]).reject(&:blank?)
    end
end
