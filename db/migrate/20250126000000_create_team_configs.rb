class CreateTeamConfigs < ActiveRecord::Migration[8.0]
  def change
    create_table :team_configs do |t|
      t.references :team,
        null: false,
          foreign_key: true,
          index: { unique: true }
      t.text :wine_batch_chat_system_prompt_override
      t.text :wine_batch_assessment_system_prompt_override

      t.timestamps
    end
  end
end
