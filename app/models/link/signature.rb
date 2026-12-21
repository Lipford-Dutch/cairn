# Standard Webhooks 1.0 symmetric signatures, as Link v1 uses them (SPEC §8.2):
#
#   webhook-signature: v1,<base64 HMAC-SHA256(key, "{id}.{timestamp}.{raw body}")>
#
# where key is the base64-decoded part of the receiver's whsec_ secret. The
# receiver checks the timestamp is within 300 seconds of its clock, then
# compares in constant time against every v1 entry of the header (several may
# be sent, space-separated, while a secret is rotated), over the raw body
# bytes as received. Checked against every vector in
# test/fixtures/files/link_v1/signing.
module Link::Signature
  TOLERANCE = 300 # seconds

  module_function

  # Never with an empty key: an HMAC under it is one anybody can make.
  def sign(secret, id, timestamp, body)
    raise ArgumentError, "no signing secret" if key(secret).empty?

    "v1," + Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key(secret), "#{id}.#{timestamp}.#{body.to_s.b}".b))
  end

  # The headers to send body under, signed now.
  def headers(secret, id, body, now: Time.now)
    timestamp = now.to_i.to_s
    { "webhook-id" => id, "webhook-timestamp" => timestamp, "webhook-signature" => sign(secret, id, timestamp, body) }
  end

  # nil when the delivery is authentic and fresh; else the Link v1 error code
  # saying why not: timestamp_out_of_window or signature_invalid.
  def problem(secret:, id:, timestamp:, signature:, body:, now: Time.now)
    return "timestamp_out_of_window" unless timestamp.to_s.match?(/\A\d{1,12}\z/)
    return "timestamp_out_of_window" if (now.to_i - timestamp.to_i).abs > TOLERANCE
    return "signature_invalid" if key(secret).empty?

    expected = sign(secret, id, timestamp, body)
    matched = signature.to_s.split(" ").any? do |entry|
      entry.start_with?("v1,") && ActiveSupport::SecurityUtils.secure_compare(entry, expected)
    end
    matched ? nil : "signature_invalid"
  end

  def key(secret)
    Base64.decode64(secret.to_s.delete_prefix(Link::Credentials::SECRET_PREFIX))
  end
end
