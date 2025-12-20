class CreateWineProfiles < ActiveRecord::Migration[8.0]
  def change
    create_table :wine_profiles do |t|
      t.belongs_to :team,
        null: false,
        foreign_key: true
      t.string :name,
        null: false
      t.text :description

      # Core measurable characteristics
      t.decimal :target_alcohol_percentage,
        null: false
      t.decimal :target_ph,
        null: false
      t.decimal :target_total_acidity_g_per_l
      t.decimal :target_residual_sugar_g_per_l

      # Profile characteristics (using strings for flexibility)
      t.string :target_tannin_level    # low/medium/high
      t.string :target_body            # light/medium/full
      t.string :target_oak_influence   # none/light/medium/heavy

      # Aging targets
      t.integer :target_aging_months

      t.timestamps

      # Ensure unique names within a team
      t.index [ :team_id, :name ],
        unique: true
    end

    # Wine batches can have an optional profile
    add_reference :wine_batches,
      :wine_profile,
      null: true,
      foreign_key: true

    # Bottling lots must have a wine profile
    add_reference :bottling_lots,
      :wine_profile,
      null: false,
      foreign_key: true
  end
end
