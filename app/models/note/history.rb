# A published note keeps its earlier versions (v0.3): when an edit changes
# its title or body, the version it replaces is saved as a NoteRevision in
# the same transaction. Drafts keep no history; their author alone has seen
# them. The web UI, the HTTP API and the MCP endpoint all edit through
# #revise, so every edit is kept, whoever makes it.
module Note::History
  extend ActiveSupport::Concern

  included do
    has_many :revisions, -> { chronological }, class_name: "NoteRevision", dependent: :delete_all, inverse_of: :note
  end

  def revise(by:, **attributes)
    transaction do
      before = snapshot unless draft? || new_record?
      super.tap do |saved|
        if saved && before && (before[:title] != title || before[:body_html] != body_html)
          revisions.create!(before)
        end
      end
    end
  end

  private
    def body_html
      body&.body&.to_html.to_s
    end

    # The version as it stands: who wrote it and when.
    def snapshot
      { title: title, body_html: body_html, body_plain: body&.to_plain_text.to_s,
        editor: last_edited_by || author, created_at: edited_at || published_at || created_at }
    end
end
