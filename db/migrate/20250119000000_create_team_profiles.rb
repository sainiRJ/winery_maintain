class CreateTeamProfiles < ActiveRecord::Migration[7.1]
  def change
    create_table :team_profiles do |t|
      t.references :team, null: false, foreign_key: true
      t.jsonb :profile_data, null: false, default: {}
      t.timestamps
    end
    
    # Add indexes for performance
    add_index :team_profiles, :profile_data, using: :gin
    
    # Add unique constraint to team_id (index already exists from references)
    add_unique_constraint :team_profiles, :team_id
    
    # Add a check constraint to ensure profile_data is a hash
    add_check_constraint :team_profiles, "jsonb_typeof(profile_data) = 'object'", name: "check_profile_data_is_object"
  end
end
