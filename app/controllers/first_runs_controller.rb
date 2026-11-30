# The first visit to a new install: the person setting it up becomes the owner.
class FirstRunsController < ApplicationController
  allow_unauthenticated_access
  before_action :require_first_run

  def new
    @member = Member.new
  end

  def create
    @member = Member.create_owner!(member_params)
    start_new_session_for @member
    redirect_to root_path, notice: "Welcome to Cairn. You are the owner."
  rescue ActiveRecord::RecordInvalid => e
    @member = e.record
    render :new, status: :unprocessable_entity
  rescue Member::AlreadySetUp
    redirect_to new_session_path
  end

  private
    def require_first_run
      redirect_to new_session_path unless Member.first_run?
    end

    def member_params
      params.expect(member: [ :name, :email_address, :password, :password_confirmation ])
    end
end
