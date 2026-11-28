# Files people attach to cards, to-dos, messages, notes and comments. A file
# goes into an item's formatted text (Action Text), so every item attaches
# files the same way. It is uploaded first, unattached and seen only by its
# uploader, then attached when the item is saved. These are the rules the web
# UI, and later the HTTP API, share; who may fetch a file is Access#see_file?.
module Upload
  # Raised when a file is over the size limit.
  class TooBig < StandardError; end

  UPLOADER_KEY = "uploaded_by_id".freeze

  # The largest file allowed, in bytes (PMB_MAX_FILE_MB, see config/application.rb).
  def self.limit
    Rails.configuration.x.max_file_size
  end

  # Starts an upload for a member: a blob waiting for its bytes, marked with
  # who uploaded it. The size is checked here and the bytes sent later must
  # match it (Active Storage refuses any other length).
  def self.start(by:, filename:, byte_size:, checksum:, content_type: nil)
    raise NotAllowed, "you cannot upload files" unless Access.new(by).upload?
    if byte_size.to_i > limit
      raise TooBig, "#{filename} is larger than the #{ActiveSupport::NumberHelper.number_to_human_size(limit)} limit"
    end

    ActiveStorage::Blob.create_before_direct_upload!(filename: filename, byte_size: byte_size.to_i,
      checksum: checksum, content_type: content_type, metadata: { UPLOADER_KEY => by.id })
  end

  # The items a file is on: cards, to-dos, messages, notes or comments.
  def self.items(blob)
    blob.attachments.includes(:record).filter_map do |attachment|
      record = attachment.record
      record = record.record if record.is_a?(ActionText::RichText)
      record if record.respond_to?(:project)
    end
  end

  def self.uploader_id(blob)
    blob.metadata[UPLOADER_KEY]
  end

  # May this file go into this item's formatted text? Yes when it is already
  # on the item, or on another item of the same project, or when it is new
  # and its uploader can see the item. So a signed id seen once cannot carry
  # a file into a project it was never on.
  def self.allowed_on?(blob, item)
    items = items(blob)
    if items.empty?
      uploader = Member.find_by(id: uploader_id(blob))
      uploader.present? && blob.byte_size <= limit && Access.new(uploader).see?(item)
    else
      items.any? { |other| other == item || other.project == item.project }
    end
  end
end
