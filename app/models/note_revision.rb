# An earlier version of a published note (v0.3). Whenever a published note's
# title or body changes, the version it had before is kept here, with who
# wrote that version and when, so the note's history can be read, compared
# line by line (NoteRevision::Diff) and restored. Restoring is an edit like
# any other: it keeps the version it replaces too.
class NoteRevision < ApplicationRecord
  belongs_to :note
  belongs_to :editor, class_name: "Member", optional: true

  delegate :project, to: :note

  scope :chronological, -> { order(:created_at, :id) }

  # Makes the note read as this version again, as an edit by by. Returns
  # false with the note's errors when it cannot be saved.
  def restore!(by:)
    note.revise(by: by, title: title, body: body_html.to_s)
  end

  def content
    ActionText::Content.new(body_html.to_s)
  end
end
