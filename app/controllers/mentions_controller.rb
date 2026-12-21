# Mentions live in the inbox under the Mentions filter.
class MentionsController < ApplicationController
  def index
    redirect_to inbox_path(filter: "mentions"), status: :see_other
  end
end
