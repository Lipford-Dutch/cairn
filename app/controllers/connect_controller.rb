# Connecting programs to Cairn: your own tokens, and how to use one. An
# agent's token is made with the agent, on the profile.
class ConnectController < ApplicationController
  def show
    @access_tokens = Current.member.access_tokens.active.newest_first
  end
end
