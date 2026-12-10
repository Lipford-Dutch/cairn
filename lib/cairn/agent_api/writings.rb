module Cairn
  class AgentApi
    # Messages and notes.
    module Writings
      def create_message(project_id:, title:, body: nil, category: nil, draft: nil)
        message = Message.write(project: find("project", project_id), by: agent, title: Input.text("title", title, required: true),
          body: html(Input.text("body", body)), category: Input.choice("category", category, Message::CATEGORIES),
          draft: Input.boolean("draft", draft) || false)
        invalid!(message) unless message.persisted?
        Shapes.writing(message)
      end

      def update_message(message_id:, publish: nil, pinned: nil, **changes)
        message = find("message", message_id)
        publish, pinned = Input.boolean("publish", publish), Input.boolean("pinned", pinned)
        details = writing_details(changes)
        details[:category] = Input.choice("category", changes[:category], Message::CATEGORIES) if changes.key?(:category)
        message.revise(by: agent, publish: publish == true, **details) || invalid!(message) if details.any? || publish
        message.pin!(by: agent) if pinned == true
        message.unpin!(by: agent) if pinned == false
        Shapes.writing(message.reload)
      end

      def create_note(project_id:, title:, body: nil, folder_id: nil, draft: nil)
        project = find("project", project_id)
        note = Note.write(project: project, by: agent, title: Input.text("title", title, required: true), body: html(Input.text("body", body)),
          folder: folder_of(project, folder_id), draft: Input.boolean("draft", draft) || false)
        invalid!(note) unless note.persisted?
        Shapes.writing(note)
      end

      def update_note(note_id:, publish: nil, **changes)
        note = find("note", note_id)
        publish = Input.boolean("publish", publish)
        position = Input.position("position", changes[:position])
        details = writing_details(changes)
        note.revise(by: agent, publish: publish == true, **details) || invalid!(note) if details.any? || publish
        note.move_to_folder!(folder_of(note.project, changes[:folder_id]), by: agent) if changes.key?(:folder_id)
        note.move_to!(position, by: agent) if position
        Shapes.writing(note.reload)
      end

      # Makes the note read as an earlier version of it again.
      def restore_note(note_id:, revision_id:)
        note = find("note", note_id)
        revision = note.revisions.find(Input.id("revision_id", revision_id, required: true))
        revision.restore!(by: agent) || invalid!(revision.note)
        Shapes.writing(note.reload)
      end

      def list_note_revisions(note_id:)
        note = find("note", note_id)
        # A client sees the note as it is, not what it was before they were shown it.
        raise ActiveRecord::RecordNotFound if access.client_on?(note.project)

        { data: note.revisions.includes(editor: :owned_by).map { |revision| Shapes.note_revision(revision) }, next_cursor: nil }
      end

      private
        def writing_details(changes)
          details = {}
          details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
          details[:body] = html(Input.text("body", changes[:body]).to_s) if changes.key?(:body)
          details
        end

        def folder_of(project, id)
          id = Input.id("folder_id", id)
          project.folders.find(id) if id
        end

        def read_markdown(type, id)
          raise Invalid, "format markdown is for #{MARKDOWN_TYPES.to_sentence(two_words_connector: " and ")}" unless MARKDOWN_TYPES.include?(type)

          item = find(type, id)
          { type: type, id: item.id, lock_version: Shapes.lock_version(item), markdown: Shapes.markdown(item) }
        end
    end
  end
end
