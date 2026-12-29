# Files people attach to cards, to-dos, messages, notes and comments. A file
# goes into an item's formatted text (Action Text), so every item attaches
# files the same way. It is uploaded first, unattached and seen only by its
# uploader, then attached when the item is saved. These are the rules the web
# UI, and later the HTTP API, share; who may fetch a file is Access#see_file?.
module Upload
  # Raised when an upload is refused: a size that is not a positive whole
  # number, or one over the limit (TooBig).
  class Refused < StandardError; end
  class TooBig < Refused; end

  UPLOADER_KEY = "uploaded_by_id".freeze

  # How long a file may wait unattached: its uploader alone sees it meanwhile,
  # and PurgeUnattachedFilesJob removes it after.
  UNATTACHED_FOR = 1.day

  # The largest file allowed, in bytes (CAIRN_MAX_FILE_MB, see config/application.rb).
  def self.limit
    Rails.configuration.x.max_file_size
  end

  # How much one member may have waiting unattached at once (decided in M12):
  # ten of the largest files. Files on items have no quota, since everyone on
  # the project sees them; files waiting are seen by no one but the uploader.
  def self.waiting_limit
    limit * 10
  end

  # Bytes of the member's uploads waiting to go onto an item.
  def self.waiting_bytes(member)
    ActiveStorage::Blob.unattached.where(created_at: UNATTACHED_FOR.ago..)
      .where("json_extract(metadata, '$.#{UPLOADER_KEY}') = ?", member.id).sum(:byte_size)
  end

  # Starts an upload for a member: a blob waiting for its bytes, marked with
  # who uploaded it. The size is checked here and the bytes sent later must
  # match it (Active Storage refuses any other length).
  def self.start(by:, filename:, byte_size:, checksum:, content_type: nil)
    raise NotAllowed, "you cannot upload files" unless Access.new(by).upload?
    size = byte_size.is_a?(Integer) ? byte_size : Integer(byte_size.to_s, 10, exception: false)
    raise Refused, "#{filename} has no size" unless size&.positive?
    if size > limit
      raise TooBig, "#{filename} is larger than the #{ActiveSupport::NumberHelper.number_to_human_size(limit)} limit"
    end
    if waiting_bytes(by) + size > waiting_limit
      raise TooBig, "#{filename} would put more than #{ActiveSupport::NumberHelper.number_to_human_size(waiting_limit)} " \
        "of your files waiting to be saved into an item; save or remove some first"
    end

    ActiveStorage::Blob.create_before_direct_upload!(filename: filename, byte_size: size,
      checksum: checksum, content_type: content_type, metadata: { UPLOADER_KEY => by.id })
  end

  # The items a file is on: cards, to-dos, messages, notes or comments
  # through their formatted text, or a ProjectFile it is the bytes of. A file
  # an earlier version of a note names is on that note (NoteRevision).
  def self.items(blob)
    blob.attachments.includes(:record).filter_map do |attachment|
      record = attachment.record
      record = record.record if record.is_a?(ActionText::RichText)
      record = record.note if record.is_a?(NoteRevision)
      record if record.respond_to?(:project)
    end.uniq
  end

  def self.uploader_id(blob)
    blob.metadata[UPLOADER_KEY]
  end

  # A file uploaded recently and not on any item yet: its uploader's alone.
  def self.fresh?(blob)
    blob.attachments.empty? && blob.created_at > UNATTACHED_FOR.ago
  end

  # Files on no item that have waited longer than UNATTACHED_FOR: uploads
  # never saved into anything, and files whose item or comment was deleted.
  def self.abandoned
    ActiveStorage::Blob.unattached.where(created_at: ...UNATTACHED_FOR.ago)
  end

  # May this file go into this item's formatted text, saved by by? Yes when
  # it is already on the item, or on another item of the same project that by
  # can see and that is not in the trash, or when it is new and its uploader
  # can see the item. So a signed id seen once cannot carry a file into a
  # project it was never on, nor out of someone else's draft or the trash.
  def self.allowed_on?(blob, item, by:)
    items = items(blob)
    if items.empty?
      uploader = Member.find_by(id: uploader_id(blob))
      uploader.present? && fresh?(blob) && blob.byte_size <= limit && Access.new(uploader).see?(item)
    else
      access = Access.new(by)
      items.any? { |other| other == item || (other.project == item.project && access.see?(other) && !access.in_trash?(other)) }
    end
  end
end
