module Cairn
  class AgentApi
    # A project's trash: putting an item in it, taking it out within 30 days,
    # and deleting it for good.
    module Trash
      KINDS = TrashBin::KINDS.keys.freeze

      def trash_item(type:, id:)
        item = find(kind(type), id)
        access.change!(item)
        item.trash!(by: agent)
        { type: type, id: item.id, title: item.title, trashed: true }
      end

      def restore_item(type:, id:)
        item = find_trashed(type, id)
        item.restore_from_trash!(by: agent)
        read_item(type, item.id)
      end

      def purge_item(type:, id:)
        item = find_trashed(type, id)
        item.purge!(by: agent)
        deleted(item)
      end

      private
        def kind(type)
          Input.choice("type", type, KINDS) or raise Invalid, "type is required"
        end

        # Through the trash of the project it is in, when that is theirs to see.
        def find_trashed(type, id)
          type = kind(type)
          id = Input.id("id", id, required: true)
          project = TrashBin::KINDS.fetch(type).trashed.find(id).project
          found = TrashBin.new(access.projects.find(project.id), agent).find_trashed(type, id)
          found or raise ActiveRecord::RecordNotFound
        end
    end
  end
end
