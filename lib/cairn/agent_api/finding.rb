module Cairn
  class AgentApi
    # Finding a record by its type and id, through what the member can see: a
    # project they are not on, a draft of someone else's, what a client is not
    # shown and anything in the trash are all not found alike.
    module Finding
      FINDERS = {
        "project" => ->(api) { api.access.projects },
        "board" => ->(api) { Board.where(project_id: api.project_ids) },
        "column" => ->(api) { Column.joins(:board).where(boards: { project_id: api.project_ids }) },
        "card" => ->(api) { Card.not_trashed.joins(:board).where(boards: { project_id: api.project_ids }) },
        "step" => ->(api) { Step.joins(card: :board).where(boards: { project_id: api.project_ids }, cards: { trashed_at: nil }) },
        "label" => ->(api) { Label.where(project_id: api.project_ids) },
        "milestone" => ->(api) { Milestone.where(project_id: api.project_ids) },
        "todo_list" => ->(api) { TodoList.where(project_id: api.project_ids) },
        "todo_group" => ->(api) { TodoGroup.joins(:todo_list).where(todo_lists: { project_id: api.project_ids }) },
        "todo" => ->(api) { Todo.not_trashed.joins(:todo_list).where(todo_lists: { project_id: api.project_ids }) },
        # Drafts are found by their author alone.
        "message" => ->(api) { api.access.readable(Message.not_trashed.where(project_id: api.project_ids)) },
        "note" => ->(api) { api.access.readable(Note.not_trashed.where(project_id: api.project_ids)) },
        "folder" => ->(api) { Folder.where(project_id: api.project_ids) },
        "project_file" => ->(api) { ProjectFile.not_trashed.where(project_id: api.project_ids) },
        "project_link" => ->(api) { ProjectLink.not_trashed.where(project_id: api.project_ids) },
        "calendar_event" => ->(api) { CalendarEvent.where(project_id: api.project_ids) },
        "check_in" => ->(api) { CheckIn.where(project_id: api.project_ids) },
        "check_in_answer" => ->(api) { CheckInAnswer.joins(:check_in).where(check_ins: { project_id: api.project_ids }) },
        "github_link" => ->(api) { GithubLink.joins(:card).where(project_id: api.project_ids, cards: { trashed_at: nil }) },
        "comment" => ->(_api) { Comment },
        "work_request" => ->(api) { WorkRequest.where(project_id: api.project_ids) }
      }.freeze

      def find(type, id)
        record = FINDERS.fetch(type).call(self).find(Input.id("id", id, required: true))
        raise ActiveRecord::RecordNotFound unless findable?(record)

        record
      end

      # The type a record is called by, or nil when it has none here.
      def self.type_of(record)
        type = record.class.name.underscore
        type if FINDERS.key?(type)
      end

      def project_ids
        access.projects.select(:id)
      end

      private
        def findable?(record)
          case record
          # Seen through what they are on, whose project was not looked up above.
          when Comment
            on = record.commentable
            on.present? && !on.try(:trashed?) && access.see?(on)
          # What was asked of an agent is the team's, on a card a client sees too.
          when WorkRequest then access.team_on?(record.project) && (record.item.nil? || access.see?(record.item))
          when GithubLink then access.see?(record.card)
          else access.see?(record)
          end
        end

        # A project the member is on the team of, for what a client is not shown.
        def team_project(id)
          project = find("project", id)
          raise ActiveRecord::RecordNotFound if access.client_on?(project)

          project
        end
    end
  end
end
