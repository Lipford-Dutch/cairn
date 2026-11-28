# Where you were @mentioned, newest first.
class MentionsController < ApplicationController
  def index
    @mentions = Mention::Inbox.new(Current.member).mentions
  end
end
