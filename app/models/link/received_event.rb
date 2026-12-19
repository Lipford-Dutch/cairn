# An event a peer pushed or Cairn pulled, by its id, so each is acted on once
# however often it arrives (SPEC §8.2 step 5).
class Link::ReceivedEvent < ApplicationRecord
  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id

  def envelope
    JSON.parse(body)
  end
end
