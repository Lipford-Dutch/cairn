# What is next across every project you are on.
class OverviewsController < ApplicationController
  def show
    overview = Overview.new(Current.member)
    @filter = Overview::FILTERS.include?(params[:filter]) ? params[:filter] : "all"
    @active_work_requests = overview.active_work_requests
    @rows = overview.rows(filter: @filter)
  end
end
