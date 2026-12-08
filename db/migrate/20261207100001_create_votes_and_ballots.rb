class CreateVotesAndBallots < ActiveRecord::Migration[8.1]
  def change
    create_table :votes do |t|
      t.references :project, null: false, foreign_key: true
      t.string :votable_type, null: false
      t.integer :votable_id, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.integer :quorum, null: false, default: 2
      t.datetime :closed_at

      t.timestamps
    end

    add_index :votes, [ :votable_type, :votable_id ], unique: true

    create_table :ballots do |t|
      t.references :vote, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.string :choice, null: false
      t.string :note

      t.timestamps
    end

    add_index :ballots, [ :vote_id, :member_id ], unique: true
  end
end
