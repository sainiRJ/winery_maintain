class AddVineCloneToVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    add_column :vineyard_blocks, :vine_clone, :string
  end
end
