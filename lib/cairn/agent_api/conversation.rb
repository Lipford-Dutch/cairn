module Cairn
  class AgentApi
    # Changing one's own comments, and reacting.
    module Conversation
      REACTABLE = %w[ card message note comment calendar_event check_in_answer project_file project_link ].freeze

      def update_comment(comment_id:, body:)
        comment = find("comment", comment_id)
        comment.revise(by: agent, body: html(Input.text("body", body, required: true))) || invalid!(comment)
        Shapes.comment(comment)
      end

      def delete_comment(comment_id:)
        comment = find("comment", comment_id)
        comment.remove(by: agent)
        deleted(comment)
      end

      # Adds a reaction, or with remove takes it away; either is fine twice.
      def react(type:, id:, emoji:, remove: nil)
        item = find(Input.choice("type", type, REACTABLE) || raise(Invalid, "type is required"), id)
        emoji = Input.choice("emoji", emoji, Reaction::EMOJIS) or raise Invalid, "emoji is required"
        if Input.boolean("remove", remove)
          Reaction.remove(reactable: item, by: agent, emoji: emoji)
        elsif !Reaction.exists?(reactable: item, member: agent, emoji: emoji)
          result = Reaction.toggle(reactable: item, by: agent, emoji: emoji)
          invalid!(result) if result.is_a?(Reaction)
        end
        counts = Reaction.where(reactable: item).group(:emoji).count
        { type: type, id: item.id, reactions: counts }
      end
    end
  end
end
