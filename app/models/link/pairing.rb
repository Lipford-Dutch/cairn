# Pairing (SPEC §5), both ways round.
#
# As the issuer, Cairn's owner mints a code (Link::PairingCode) and the other
# app sends it with POST /api/link/v1/pair; #accept checks the request,
# spends the code in one conditional update and makes the connection, with
# Cairn's own inbound credentials in the answer. Every problem with the code
# itself, unknown, expired, used or voided, is the same pairing_code_invalid.
#
# As the initiator, Cairn's owner pastes the other app's address and code;
# #connect! reads its discovery document through the address guard, sends
# Cairn's credentials with the code, stores what comes back and confirms it
# with GET /connection.
class Link::Pairing
  class Failed < StandardError; end

  DISCOVERY_PATH = "/.well-known/lipford-dutch.json".freeze

  def initialize(origin:)
    @origin = origin
  end

  # Issuer: the answer to a pair request (a Hash), or raises Link::Error.
  def accept(body)
    raise invalid("The request body must be a JSON object.") unless body.is_a?(Hash)
    raise Link::Error.new("protocol_unsupported", "This install speaks link/v1.", status: 400) if body.key?("protocol") && body["protocol"] != Link::PROTOCOL
    problems = Link::Schema.errors("pair-request", body)
    raise invalid("The pairing request is not valid: #{problems.to_sentence}") if problems.any?

    code = Link::PairingCode.find_usable(body["code"]) or raise code_invalid
    check_peer!(code, body["peer"])
    raise code_invalid unless code.consume!

    connection = Link::Connection.create!(
      role: "issuer", created_by: code.created_by, local_origin: @origin, **peer_attributes(body["peer"]),
      scopes_granted_to_peer: code.scopes, scopes_granted_by_peer: body["scopes"],
      allow_private: code.allow_private, allowed_template_ids: code.allowed_template_ids,
      incoming_token_digest: Link::Credentials.digest(token = Link::Credentials.new_token),
      incoming_signing_secret_ciphertext: Link::Credentials.encrypt(secret = Link::Credentials.new_signing_secret),
      outgoing_token_ciphertext: Link::Credentials.encrypt(body.dig("credentials", "token")),
      outgoing_signing_secret_ciphertext: Link::Credentials.encrypt(body.dig("credentials", "signing_secret")))

    { protocol: Link::PROTOCOL, connection_id: connection.public_id, peer: own_identity,
      credentials: { token: token, signing_secret: secret }, scopes: connection.scopes_granted_to_peer,
      created_at: connection.created_at.utc.iso8601 }
  end

  # Initiator: pairs with the app at peer_origin using its code. Returns the
  # connection, or raises Failed with a sentence for the owner.
  def connect!(by:, peer_origin:, code:, scopes:, allow_private: false, template_ids: [])
    raise NotAllowed, "only the owner of Cairn connects apps" unless by&.owner? && by.active?
    peer_origin = peer_origin.to_s.strip.downcase.chomp("/")
    raise Failed, "Give the other app's address as https://host, with nothing after it." unless Link::Address.origin?(peer_origin)
    raise Failed, "That address is on this machine or a private network; tick “Allow private addresses” to use it." if Link::Address.private?(peer_origin) && !allow_private
    raise Failed, "That is not a pairing code; it starts with ldpair_." unless Link::Credentials::CODE.match?(code.to_s.strip)
    raise Failed, "This install's own address is not set (CAIRN_URL)." unless Link::Address.origin?(@origin)

    discover!(peer_origin, allow_private)
    token, secret = Link::Credentials.new_token, Link::Credentials.new_signing_secret
    granted = Array(scopes).map(&:to_s) & Link::SCOPES
    request = { protocol: Link::PROTOCOL, code: code.to_s.strip, peer: own_identity,
      credentials: { token: token, signing_secret: secret }, scopes: granted }
    answer = Link::Client.new(peer_origin, allow_private: allow_private).post("#{Link::BASE_PATH}/pair", request.to_json)
    reply = answer.json
    raise Failed, refusal(answer) unless answer.status == 201 && reply.is_a?(Hash)
    raise Failed, "The other app answered with something that is not a Link v1 pairing." unless Link::Schema.valid?("pair-response", reply)
    raise Failed, "The other app says its address is #{reply.dig("peer", "origin")}, not #{peer_origin}." unless reply.dig("peer", "origin") == peer_origin

    connection = Link::Connection.create!(
      role: "initiator", created_by: by, local_origin: @origin, **peer_attributes(reply["peer"]),
      scopes_granted_to_peer: granted, scopes_granted_by_peer: reply["scopes"],
      allow_private: ActiveModel::Type::Boolean.new.cast(allow_private) || false,
      allowed_template_ids: Project.templates.where(id: Array(template_ids).compact_blank).pluck(:id),
      incoming_token_digest: Link::Credentials.digest(token),
      incoming_signing_secret_ciphertext: Link::Credentials.encrypt(secret),
      outgoing_token_ciphertext: Link::Credentials.encrypt(reply.dig("credentials", "token")),
      outgoing_signing_secret_ciphertext: Link::Credentials.encrypt(reply.dig("credentials", "signing_secret")))
    confirm(connection)
    connection
  rescue Link::Client::Failed => error
    raise Failed, "The other app could not be reached: #{error.message}"
  end

  private
    def own_identity
      { app: Link::APP, version: Cairn::VERSION, instance_id: Link::Identity.instance_id, origin: @origin,
        receives_push: !Link::Address.development?(@origin) }
    end

    def peer_attributes(peer)
      { peer_app: peer["app"], peer_version: peer["version"], peer_instance_id: peer["instance_id"],
        peer_origin: peer["origin"], peer_server_origin: peer["server_origin"], peer_receives_push: peer["receives_push"] }
    end

    def check_peer!(code, peer)
      if peer["instance_id"] == Link::Identity.instance_id
        code.record_failure!
        raise invalid("An install cannot pair with itself.")
      end
      if Link::Connection.not_revoked.exists?(peer_instance_id: peer["instance_id"])
        code.record_failure!
        raise invalid("This install is already connected to that app; disconnect it first.")
      end
      private_address = Link::Address.private?(peer["origin"]) || (peer["server_origin"].present? && Link::Address.private?(peer["server_origin"]))
      if private_address && !code.allow_private
        code.record_failure!
        raise Link::Error.new("address_not_allowed", "That address is private; the owner must allow private addresses when making the code.", status: 403)
      end
    end

    def discover!(peer_origin, allow_private)
      answer = Link::Client.new(peer_origin, allow_private: allow_private).get(DISCOVERY_PATH)
      document = answer.json if answer.success?
      raise Failed, "No Link v1 app answers at #{peer_origin}." unless document.is_a?(Hash) && document["protocol"] == Link::PROTOCOL
      raise Failed, "The app at #{peer_origin} describes itself in a way Link v1 does not allow." unless Link::Schema.valid?("discovery", document)
    end

    def confirm(connection)
      answer = connection.client.get("#{Link::BASE_PATH}/connection")
      connection.update!(last_error: "The other app did not confirm the connection (#{answer.status}).") unless answer.success?
    rescue Link::Client::Failed => error
      connection.update!(last_error: error.message.truncate(250))
    end

    def refusal(answer)
      message = answer.json.is_a?(Hash) ? answer.json.dig("error", "message") : nil
      case answer.error_code
      when "pairing_code_invalid" then "That code was not accepted. Codes work once, for ten minutes; make a new one."
      else message.presence || "The other app refused the pairing (#{answer.status})."
      end
    end

    def invalid(message)
      Link::Error.new("invalid_request", message, status: 400)
    end

    def code_invalid
      Link::Error.new("pairing_code_invalid", "That pairing code is not valid. Ask the owner for a new one.", status: 400)
    end
end
