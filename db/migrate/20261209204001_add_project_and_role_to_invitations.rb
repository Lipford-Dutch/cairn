class AddProjectAndRoleToInvitations < ActiveRecord::Migration[8.1]
  def change
    add_reference :invitations, :project, null: true, foreign_key: { on_delete: :nullify }
    add_column :invitations, :role, :string, null: false, default: "member"
  end
end
