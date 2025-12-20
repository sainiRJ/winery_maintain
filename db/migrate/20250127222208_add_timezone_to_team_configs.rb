class AddTimezoneToTeamConfigs < ActiveRecord::Migration[8.0]
  def change
    add_column :team_configs, :timezone, :string, null: false, default: "Eastern Time (US & Canada)"
  end
end
