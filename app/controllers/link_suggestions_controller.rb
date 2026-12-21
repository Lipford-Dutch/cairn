# Items in a project for the editor's [[ link prompt (<lexxy-prompt>).
class LinkSuggestionsController < ApplicationController
  include ProjectScoped
  open_to_clients :index

  def index
    @items = LinkSuggestions.new(Current.member, @project, params[:filter]).items
    render layout: false
  end
end
