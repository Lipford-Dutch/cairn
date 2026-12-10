require "net/smtp"
require "openssl"

# Sends a member's waiting notifications in one email (see Notification).
#
# A mail server that cannot be reached, or refuses, is tried five times over
# about six minutes. The notifications stay waiting throughout, so when those
# run out SweepPendingEmailsJob starts again. One member's batches run one at
# a time: a second finds what the first sent no longer waiting.
class EmailBatchJob < ApplicationJob
  TRANSIENT = [ Net::SMTPError, Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, SocketError, IOError, OpenSSL::SSL::SSLError,
    Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EPIPE, Errno::ETIMEDOUT, Errno::EHOSTUNREACH, Errno::ENETUNREACH ].freeze

  limits_concurrency to: 1, key: ->(member) { member }, duration: 10.minutes

  retry_on(*TRANSIENT, wait: :polynomially_longer, attempts: 5) do |job, error|
    member = job.arguments.first
    Rails.logger.error("Email to member #{member.id} could not be sent (#{error.class}); SweepPendingEmailsJob will try again")
  end
  discard_on ActiveJob::DeserializationError

  def perform(member)
    Notification.send_pending_email(member)
  end
end
