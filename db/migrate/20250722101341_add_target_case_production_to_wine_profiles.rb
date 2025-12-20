class AddTargetCaseProductionToWineProfiles < ActiveRecord::Migration[8.0]
  def change
    add_column :wine_profiles, :target_case_production, :integer
  end
end
