# A project's ties to other apps (v0.4): the GitHub repository whose webhook
# keeps linked pull requests and issues in step, the outbound webhooks that
# tell other apps what happened, and the public share links made in it.
#
# GitHub signs each delivery with a secret the team pastes into GitHub. Cairn
# makes it (zero configuration: no key to set) and must keep it to check the
# signature, so it is stored as GitHub stores it and shown only to the team,
# once, when made or rotated.
module Project::Integrations
  extend ActiveSupport::Concern

  REPO = %r{\A[A-Za-z0-9-]+/[A-Za-z0-9._-]+\z}

  included do
    has_many :github_links, dependent: :destroy
    has_many :webhooks, dependent: :destroy
    has_many :share_links, dependent: :destroy

    normalizes :github_repo, with: ->(repo) { repo.to_s.strip.delete_prefix("https://github.com/").delete_suffix("/").presence }
    validates :github_repo, format: { with: REPO, message: "must be owner/name, like Lipford-Dutch/cairn" }, allow_nil: true
  end

  # Sets the repository (owner/name, or blank for none). Returns false with
  # errors when it is not one.
  def connect_github(repo:, by:)
    Access.new(by).change!(self)
    update(github_repo: repo)
  end

  # Makes a new GitHub webhook secret, replacing any before it. Returns the
  # secret, for the team to paste into GitHub.
  def rotate_github_secret!(by:)
    Access.new(by).change!(self)
    secret = SecureRandom.hex(32)
    update!(github_webhook_secret: secret)
    secret
  end

  def github_connected?
    github_webhook_secret.present?
  end

  # Does signature (GitHub's X-Hub-Signature-256 header, "sha256=<hex>") sign
  # body with this project's secret? Compared in constant time.
  def github_signature_valid?(body, signature)
    return false if github_webhook_secret.blank? || signature.blank?

    expected = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", github_webhook_secret, body.to_s)
    ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
  end
end
