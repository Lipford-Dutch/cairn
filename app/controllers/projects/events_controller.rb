# What changed in one project, newest first.
class Projects::EventsController < ApplicationController
  include ProjectScoped

  def index
    @feed = Activity.new(Current.member, project: @project)
    @events = @feed.events(before: params[:before])
  end
end
