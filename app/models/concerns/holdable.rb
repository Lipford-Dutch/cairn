# A to-do or card put on hold: blocked, waiting on something outside it, with
# an optional one-line reason. Releasing it clears the reason. Set through
# #revise (on_hold, on_hold_reason) like any other detail.
module Holdable
  extend ActiveSupport::Concern

  REASON_MAX = 140

  included do
    normalizes :on_hold_reason, with: ->(reason) { reason.squish.presence }
    validates :on_hold_reason, length: { maximum: REASON_MAX }
    before_save { self.on_hold_reason = nil unless on_hold? }

    scope :on_hold, -> { where(on_hold: true) }
  end

  # "On hold" or "On hold: waiting on the inspector".
  def on_hold_label
    [ "On hold", on_hold_reason ].compact.join(": ") if on_hold?
  end
end
