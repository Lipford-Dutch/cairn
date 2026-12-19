# The secrets of Link v1 (SPEC §5): bearer tokens (ldlink_), one-use pairing
# codes (ldpair_) and Standard Webhooks signing secrets (whsec_). Tokens and
# codes Cairn issues are kept only as SHA-256 digests; tokens and secrets it
# must present or use later are kept encrypted with a key derived from
# SECRET_KEY_BASE, and never logged or shown again.
module Link::Credentials
  TOKEN_PREFIX = "ldlink_".freeze
  CODE_PREFIX = "ldpair_".freeze
  SECRET_PREFIX = "whsec_".freeze
  TOKEN = /\Aldlink_[1-9A-HJ-NP-Za-km-z]{32,64}\z/
  CODE = /\Aldpair_[1-9A-HJ-NP-Za-km-z]{16,32}\z/

  module_function

  def new_token
    TOKEN_PREFIX + SecureRandom.base58(44)
  end

  def new_code
    CODE_PREFIX + SecureRandom.base58(22)
  end

  def new_signing_secret
    SECRET_PREFIX + Base64.strict_encode64(SecureRandom.random_bytes(32))
  end

  def digest(value)
    OpenSSL::Digest::SHA256.hexdigest(value.to_s)
  end

  def encrypt(value)
    encryptor.encrypt_and_sign(value.to_s) if value.present?
  end

  def decrypt(ciphertext)
    encryptor.decrypt_and_verify(ciphertext) if ciphertext.present?
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  def encryptor
    key = Rails.application.key_generator.generate_key("cairn link v1 credentials", ActiveSupport::MessageEncryptor.key_len)
    ActiveSupport::MessageEncryptor.new(key)
  end
end
