# A request a token made with an Idempotency-Key, and how it was answered, so
# sending it again answers the same instead of doing it twice. Kept for a
# day. One with no status yet is still running.
class IdempotencyKey < ApplicationRecord
  KEEP_FOR = 1.day
  # A request that has not answered in this long died; its key may be used again.
  RUNNING_FOR = 10.minutes
  MAX_LENGTH = 255

  belongs_to :access_token

  # The key is already in use: by a different request (:different) or by the
  # same one, still running (:running).
  class Conflict < StandardError
    attr_reader :kind

    def initialize(kind)
      @kind = kind
      super(kind == :running ? "a request with this Idempotency-Key is still running" : "this Idempotency-Key was used for a different request")
    end
  end

  scope :expired, -> { where(created_at: ...KEEP_FOR.ago) }

  # Takes the key for a request with this fingerprint. Returns the record:
  # new (#replay? false), to be finished or released, or already answered.
  def self.take!(token, key, fingerprint)
    where(access_token: token, key: key).expired.or(where(access_token: token, key: key, status: nil, created_at: ...RUNNING_FOR.ago)).delete_all
    create!(access_token: token, key: key, fingerprint: fingerprint)
  rescue ActiveRecord::RecordNotUnique
    found = find_by(access_token: token, key: key) or retry
    raise Conflict.new(:different) unless found.fingerprint == fingerprint
    raise Conflict.new(:running) unless found.replay?

    found
  end

  # A digest of what was asked, the same however a JSON object's keys are ordered.
  def self.fingerprint(method, path, parameters)
    OpenSSL::Digest::SHA256.hexdigest([ method, path, JSON.generate(canonical(parameters)) ].join("\n"))
  end

  def self.canonical(value)
    case value
    when Hash then value.map { |key, inner| [ key.to_s, canonical(inner) ] }.sort_by(&:first).to_h
    when Array then value.map { |inner| canonical(inner) }
    when ActionDispatch::Http::UploadedFile
      { "file" => value.original_filename.to_s, "sha256" => OpenSSL::Digest::SHA256.file(value.path).hexdigest }
    else value
    end
  end

  def replay?
    status.present?
  end

  def finish!(status, body)
    update!(status: status, body: body)
  end
end
