# GitHub (v0.4): a card linked to a pull request or issue, kept in step by
# GitHub's signed webhook. A project names its repository and holds the secret
# GitHub signs with; the secret is shown to the team so it can be pasted into
# GitHub, so it is kept as GitHub keeps it, not as a digest.
class CreateGithubLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :github_links do |t|
      t.references :card, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.string :repo, null: false
      t.string :kind, null: false
      t.integer :number, null: false
      t.string :url, null: false
      t.string :title
      t.string :state, null: false, default: "open"
      t.string :ci_status
      t.string :head_sha
      t.boolean :auto_complete, null: false, default: true

      t.timestamps
    end
    add_index :github_links, [ :card_id, :repo, :number ], unique: true
    add_index :github_links, [ :project_id, :repo, :number ]
    add_index :github_links, [ :project_id, :head_sha ]

    add_column :projects, :github_repo, :string
    add_column :projects, :github_webhook_secret, :string
  end
end
