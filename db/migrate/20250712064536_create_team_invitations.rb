class CreateTeamInvitations < ActiveRecord::Migration[8.0]
  def change
    create_table :team_invitations do |t|
      t.string :name
      t.string :email
      t.string :role
      t.references :team, null: false, foreign_key: true
      t.string :status

      t.timestamps
    end
  end
end
