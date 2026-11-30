class RewriteOldMentionContentType < ActiveRecord::Migration[8.1]
  OLD = "application/vnd.pmb.mention".freeze
  NEW = "application/vnd.cairn.mention".freeze

  # Mentions saved before the rename carry the old content type inside the
  # stored text. Rewrite it so every stored body names the new one.
  def up
    swap OLD, NEW
  end

  def down
    swap NEW, OLD
  end

  private
    def swap(from, to)
      execute sanitize_sql([ "UPDATE action_text_rich_texts SET body = REPLACE(body, ?, ?) WHERE body LIKE ?", from, to, "%#{from}%" ])
    end

    def sanitize_sql(args)
      ActiveRecord::Base.sanitize_sql_array(args)
    end
end
