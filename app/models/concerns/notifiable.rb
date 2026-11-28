# Something members may be told about: an event or a mention (M10). Once it
# is committed, NotifyJob hands it to Notifier, the one place that decides who
# is told and how. Nothing is queued for events no one is told about.
module Notifiable
  extend ActiveSupport::Concern

  included do
    after_create_commit -> { NotifyJob.perform_later(self) }, if: -> { Notifier.concerns?(self) }
  end
end
