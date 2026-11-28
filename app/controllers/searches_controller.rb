# The search page. Search decides what the member signed in may find.
class SearchesController < ApplicationController
  def show
    @search = Search.new(Current.member, params[:q], project_id: params[:project_id], kind: params[:kind])
    response.status = :unprocessable_entity if @search.error
  end
end
