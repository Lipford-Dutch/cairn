# A link to a page elsewhere, kept in a project's Docs & Files (v0.3). Only
# http:// and https:// addresses are taken, so a link can never run script
# (javascript:) or carry a page of its own (data:) when someone opens it.
class ProjectLink < ApplicationRecord
  include VaultItem
  include Commentable, Reactable, Searchable
  include Trashable

  SCHEMES = %w[ http https ].freeze
  MAX_URL = 2_000
  MAX_DESCRIPTION = 2_000

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :events, as: :eventable, dependent: :delete_all

  normalizes :title, with: ->(title) { title.squish }
  normalizes :url, with: ->(url) { url.strip }
  normalizes :description, with: ->(text) { text.strip.presence }
  validates :title, presence: true, length: { maximum: 200 }
  validates :url, presence: true, length: { maximum: MAX_URL }
  validates :description, length: { maximum: MAX_DESCRIPTION }
  validate :url_is_web_address

  scope :ordered, -> { order(:position, :id) }

  # Whether a string is an http:// or https:// address with a host and
  # nothing that could be read as anything else.
  def self.web_address?(url)
    return false unless url.is_a?(String) && url.length <= MAX_URL
    return false if url.match?(/[[:cntrl:][:space:]]/)

    uri = URI.parse(url)
    SCHEMES.include?(uri.scheme&.downcase) && uri.host.present? && uri.is_a?(URI::HTTP)
  rescue URI::InvalidURIError
    false
  end

  # Adds a link to a project, into folder when given. A blank title takes
  # the address's host. Returns it, unsaved with errors when invalid.
  def self.add(project:, by:, url:, title: nil, description: nil, folder: nil)
    Access.new(by).change!(project)
    raise NotAllowed, "that folder is in another project" if folder && folder.project_id != project.id

    link = new(project: project, folder: folder, created_by: by, url: url.to_s, description: description)
    link.title = title.presence || link.host || url
    link.position = Vault.next_position(project, folder)
    link.save
    link
  end

  def revise(by:, **attributes)
    Access.new(by).change!(self)
    update(attributes.slice(:title, :url, :description, :visible_to_clients))
  end

  def remove(by:)
    transaction do
      Access.new(by).change!(self)
      destroy!
    end
  end

  # The address's host, "example.com", or nil.
  def host
    URI.parse(url.to_s).host&.delete_prefix("www.") if ProjectLink.web_address?(url)
  rescue URI::InvalidURIError
    nil
  end

  # What search indexes besides the title: the address and the description.
  def search_text
    [ url, description ].compact_blank.join("\n")
  end

  private
    def url_is_web_address
      return if url.blank?

      errors.add(:url, "must be a web address starting with http:// or https://") unless ProjectLink.web_address?(url)
    end
end
