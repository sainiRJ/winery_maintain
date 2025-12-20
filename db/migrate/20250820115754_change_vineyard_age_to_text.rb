class ChangeVineyardAgeToText < ActiveRecord::Migration[8.0]
  def change
    change_column :vineyard_blocks, :vineyard_age, :string
  end
end