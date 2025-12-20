class AddVineyardPromptsToTeamConfigs < ActiveRecord::Migration[8.0]
  def change
    add_column :team_configs, :vineyard_block_chat_system_prompt_override, :text
    add_column :team_configs, :vineyard_block_assessment_system_prompt_override, :text
  end
end
