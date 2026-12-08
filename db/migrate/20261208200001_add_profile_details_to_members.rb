# Optional details a person shows on their profile: a title, where they are,
# and a short status. The picture itself is an Active Storage attachment.
class AddProfileDetailsToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :title, :string, limit: 100
    add_column :members, :location, :string, limit: 100
    add_column :members, :status, :string, limit: 140
  end
end
