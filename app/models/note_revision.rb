# An earlier version of a published note (v0.3). Whenever a published note's
# title or body changes, the version it had before is kept here, with who
# wrote that version and when, so the note's history can be read, compared
# line by line (NoteRevision::Diff) and restored. Restoring is an edit like
# any other: it keeps the version it replaces too.
#
# The files a version names are attached to it, so a file edited out of the
# note is still held (PurgeUnattachedFilesJob leaves it) while a version
# names it, and Upload.items counts it as on the note, so restoring the
# version can put it back. Destroying the version lets the file go.
class NoteRevision < ApplicationRecord
  belongs_to :note
  belongs_to :editor, class_name: "Member", optional: true
  has_many_attached :files, dependent: :detach

  delegate :project, to: :note

  after_create :hold_files

  scope :chronological, -> { order(:created_at, :id) }

  # Makes the note read as this version again, as an edit by by. Returns
  # false with the note's errors when it cannot be saved.
  def restore!(by:)
    note.revise(by: by, title: title, body: body_html.to_s)
  end

  def content
    ActionText::Content.new(body_html.to_s)
  end

  # Attaches the files this version names that it does not hold yet.
  def hold_files
    held = files.blobs.ids
    blobs = content.attachables.grep(ActiveStorage::Blob).uniq.reject { |blob| held.include?(blob.id) }
    files.attach(blobs) if blobs.any?
  end
end
