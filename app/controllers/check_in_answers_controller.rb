# Posting, editing and deleting answers to an Automatic Check-in.
class CheckInAnswersController < ApplicationController
  include ProjectScoped

  before_action :set_check_in
  before_action :set_answer, only: %i[ edit update destroy ]

  def create
    given = given_asked_on
    asked_on = parse_asked_on(given)
    # Never taken for today's round: that would replace the answer it has.
    if asked_on.nil? && !(given.nil? || given.is_a?(String) && given.blank?)
      return redirect_to project_check_in_path(@project, @check_in), alert: "Answer not posted: its date is not one.", status: :see_other
    end

    @answer = @check_in.answer(by: Current.member, body: answer_params[:body], asked_on: asked_on)
    if @answer.persisted?
      redirect_to project_check_in_path(@project, @check_in, anchor: helpers.dom_id(@answer)),
        notice: "Answer posted.", status: :see_other
    else
      redirect_to project_check_in_path(@project, @check_in),
        alert: @answer.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def edit
    access.change!(@answer)
    raise NotAllowed, "you can only edit your own answer" unless @answer.member == Current.member
  end

  def update
    if @answer.revise(by: Current.member, body: answer_params[:body])
      redirect_to project_check_in_path(@project, @check_in, anchor: helpers.dom_id(@answer)),
        notice: "Answer updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @answer.remove(by: Current.member)
    redirect_to project_check_in_path(@project, @check_in), notice: "Answer deleted.", status: :see_other
  end

  private
    def set_check_in
      @check_in = @project.check_ins.find(params[:check_in_id])
    end

    def set_answer
      @answer = @check_in.answers.find(params[:id])
    end

    def answer_params
      params.expect(check_in_answer: [ :body, :asked_on ])
    end

    # As it was sent: expect drops a list or a hash, which would then read as
    # no date given.
    def given_asked_on
      answer = params[:check_in_answer]
      answer[:asked_on] if answer.is_a?(ActionController::Parameters)
    end

    def parse_asked_on(value)
      Date.iso8601(value) if value.is_a?(String) && value.present?
    rescue ArgumentError # Date::Error, or a text too long to read
      nil
    end
end
