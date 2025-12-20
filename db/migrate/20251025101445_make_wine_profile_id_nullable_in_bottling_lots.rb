class MakeWineProfileIdNullableInBottlingLots < ActiveRecord::Migration[8.0]
  def change
    change_column_null :bottling_lots, :wine_profile_id, true
  end
end