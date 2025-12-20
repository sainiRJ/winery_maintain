class AddZipcodeToVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    add_column :vineyard_blocks, :zipcode, :string
  end
end
