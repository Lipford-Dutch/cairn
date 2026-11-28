# An announcement or a discussion on a project's message board. Listed newest
# first, with pinned messages above the rest.
class Message < ApplicationRecord
  include Writing, Message::Pinning
  include Writing::Activity
  include Searchable

  scope :newest_first, -> { order(published_at: :desc, id: :desc) }
end
