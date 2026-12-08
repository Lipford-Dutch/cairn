class AddPresenceToConnectorTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :connector_tokens, :last_seen_at, :datetime
    add_column :connector_tokens, :machine_name, :string
  end
end
