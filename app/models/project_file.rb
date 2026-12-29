# A file uploaded straight to a project's Docs & Files (v0.3), with a title
# and an optional description, rather than into an item's formatted text.
# Its bytes are an Active Storage attachment like any other stored file, so
# it follows the same rules (docs/PLAN.md "Stored files"): CAIRN_MAX_FILE_MB
# caps it, FilesController sends it only after Access#see_file? (whoever
# sees the file record sees its bytes), and only verified images are shown
# inline (Upload::Serving).
class ProjectFile < ApplicationRecord
  include VaultItem
  include Commentable, Reactable, Searchable
  include Trashable

  MAX_DESCRIPTION = 2_000
  # The most files taken in one upload.
  MAX_PER_UPLOAD = 20

  belongs_to :project
  belongs_to :uploaded_by, class_name: "Member"
  has_one_attached :file
  has_many :events, as: :eventable, dependent: :delete_all

  normalizes :title, with: ->(title) { title.squish }
  normalizes :description, with: ->(text) { text.strip.presence }
  validates :title, presence: true, length: { maximum: 200 }
  validates :description, length: { maximum: MAX_DESCRIPTION }
  validate :file_present_and_within_limit

  scope :ordered, -> { order(:position, :id) }

  # Uploads files (Rack uploaded files, or anything with #original_filename,
  # #size and #read) to a project, into folder when given. All or nothing:
  # each must be within the limit. Returns the saved records, or raises
  # Upload::Refused (Upload::TooBig) before anything is stored.
  def self.upload(project:, by:, files:, folder: nil)
    Access.new(by).change!(project)
    raise NotAllowed, "that folder is in another project" if folder && folder.project_id != project.id

    files = Array(files).compact_blank
    raise Upload::Refused, "choose at least one file" if files.empty?
    raise Upload::Refused, "upload at most #{MAX_PER_UPLOAD} files at once" if files.size > MAX_PER_UPLOAD

    files.each do |file|
      raise Upload::Refused, "#{file.original_filename} is empty" unless file.size.to_i.positive?
      if file.size > Upload.limit
        raise Upload::TooBig, "#{file.original_filename} is larger than the " \
          "#{ActiveSupport::NumberHelper.number_to_human_size(Upload.limit)} limit"
      end
    end

    transaction do
      position = Vault.next_position(project, folder)
      files.each_with_index.map do |file, index|
        name = ActiveStorage::Filename.new(file.original_filename.to_s).sanitized
        record = new(project: project, folder: folder, uploaded_by: by, title: title_from(name), position: position + index)
        record.file.attach(io: file, filename: name, content_type: file.try(:content_type).presence,
          metadata: { Upload::UPLOADER_KEY => by.id })
        record.save!
        record
      end
    end
  end

  # "site-plan_v2.pdf" becomes "site-plan_v2".
  def self.title_from(filename)
    base = File.basename(filename.to_s, ".*").squish
    (base.presence || filename.to_s.presence || "Untitled file").first(200)
  end

  # Changes the title, description, or client visibility. Returns false with errors when invalid.
  def revise(by:, **attributes)
    Access.new(by).change!(self)
    update(attributes.slice(:title, :description, :visible_to_clients))
  end

  # Deletes the file record and its bytes.
  def remove(by:)
    transaction do
      Access.new(by).change!(self)
      destroy!
    end
  end

  # Who added it, by the name Notifier and Subscribable look for.
  def created_by
    uploaded_by
  end

  def filename
    file.attached? ? file.filename.to_s : ""
  end

  def byte_size
    file.attached? ? file.blob.byte_size : 0
  end

  # Shown as an image on the page (by its declared type; serving checks the bytes too).
  def image?
    file.attached? && Upload::Serving.image?(file.blob)
  end

  # "PDF", "CSV", "ZIP": up to four letters of its extension, or "FILE".
  def extension_label
    ext = file.attached? ? file.filename.extension_without_delimiter.to_s : ""
    ext.match?(/\A[[:alnum:]]{1,6}\z/) ? ext.upcase.first(4) : "FILE"
  end

  # What search indexes besides the title: the file's name and its description.
  def search_text
    [ filename, description ].compact_blank.join("\n")
  end

  private
    def file_present_and_within_limit
      if !file.attached?
        errors.add(:file, "must be chosen")
      elsif file.blob.byte_size > Upload.limit
        errors.add(:file, "is larger than the #{ActiveSupport::NumberHelper.number_to_human_size(Upload.limit)} limit")
      end
    end
end
