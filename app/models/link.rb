# Link v1 (docs/LINK.md): an opt-in protocol by which this install pairs with
# another independently installed app (a CRM, a datastore, a chat), shows
# plain-text previews of each other's records and pushes signed events. It is
# not shared login, a shared database or a sync engine, and nothing of it
# shows until the install's owner makes a connection.
#
# The contract is the JSON Schemas in config/link_v1/schemas, copied from the
# link-protocol repository; Link::Schema checks what is received and sent.
module Link
  PROTOCOL = "link/v1".freeze
  APP = "cairn".freeze
  BASE_PATH = "/api/link/v1".freeze

  # Scopes Cairn grants a peer, and those it understands from one.
  # projects:write is the rapport <-> cairn profile's (SPEC §11.2), items:write
  # the cairn <-> techat profile's (SPEC §12.3).
  SCOPES = %w[ previews:read events:read events:write projects:write items:write ].freeze

  def self.table_name_prefix
    "link_"
  end

  # A Link v1 error: an HTTP status, one of the protocol's codes, and a
  # sentence for a person (error.schema.json).
  class Error < StandardError
    attr_reader :code, :status, :retry_after

    def initialize(code, message, status:, retry_after: nil)
      @code, @status, @retry_after = code, status, retry_after
      super(message)
    end

    def as_json(*)
      { error: { code: code, message: message, retry_after: retry_after }.compact }
    end
  end

  # This install's address, as peers and record URLs see it: CAIRN_URL's
  # origin, else the request's (in development and tests).
  def self.origin(request = nil)
    base = Cairn::Deployment.base_url || request&.base_url
    return if base.blank?

    uri = URI.parse(base)
    port = uri.port == uri.default_port ? "" : ":#{uri.port}"
    "#{uri.scheme}://#{uri.host.downcase}#{port}"
  end

  # Are there any connections at all? Nothing about Link shows until there is one.
  def self.connected?
    Connection.not_revoked.exists?
  end
end
