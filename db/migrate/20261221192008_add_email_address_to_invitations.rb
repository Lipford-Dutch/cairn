class AddEmailAddressToInvitations < ActiveRecord::Migration[8.1]
  def change
    add_column :invitations, :email_address, :string
  end
end
