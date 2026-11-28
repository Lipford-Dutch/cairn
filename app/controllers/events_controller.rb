# What changed across all your projects, newest first.
class EventsController < ApplicationController
  def index
    @feed = Activity.new(Current.member)
    @events = @feed.events(before: params[:before])
  end
end
