# A peer's event ID prevents duplicate delivery from repeating its effects (SPEC §8.2).
class Link::ReceivedEvent < ApplicationRecord
  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id

  def envelope
    JSON.parse(body)
  end
end
