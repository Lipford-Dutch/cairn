# Earlier versions of a note now hold the files they name (NoteRevision), so
# a file edited out of a doc is not purged while a version names it. This
# attaches, for the versions kept before that, the files they name that
# still exist. A file already purged cannot be brought back.
class HoldFilesNamedInNoteRevisions < ActiveRecord::Migration[8.1]
  def up
    NoteRevision.reset_column_information
    NoteRevision.where("body_html LIKE ?", "%action-text-attachment%").find_each(&:hold_files)
  end

  def down
    ActiveStorage::Attachment.where(record_type: "NoteRevision", name: "files").delete_all
  end
end
