# What is next across every project you are on.
class OverviewsController < ApplicationController
  def show
    @rows = Overview.new(Current.member).rows
  end
end
