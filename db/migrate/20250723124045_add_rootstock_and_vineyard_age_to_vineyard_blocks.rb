class AddRootstockAndVineyardAgeToVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    add_column :vineyard_blocks, :rootstock, :string
    add_column :vineyard_blocks, :vineyard_age, :integer
  end
end
