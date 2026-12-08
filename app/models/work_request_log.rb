# Live progress telemetry sent by a connector while an agent is working on a
# WorkRequest (v0.4). Messages are capped at 500 characters and each request
# retains at most 100 entries. Creating a log refreshes the item's work panel
# over Turbo Streams.
class WorkRequestLog < ApplicationRecord
  KINDS = %w[ info step tool error ].freeze
  MAX_MESSAGE_LENGTH = 500
  MAX_LOGS_PER_REQUEST = 100

  belongs_to :work_request

  normalizes :message, with: ->(text) { text.to_s.strip.first(MAX_MESSAGE_LENGTH) }

  validates :kind, inclusion: { in: KINDS }
  validates :message, presence: true, length: { maximum: MAX_MESSAGE_LENGTH }

  after_create_commit :announce_progress

  private
    def announce_progress
      work_request.item&.announce_work_change
    end
end
