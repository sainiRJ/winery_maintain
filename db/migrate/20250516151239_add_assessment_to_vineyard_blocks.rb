class AddAssessmentToVineyardBlocks < ActiveRecord::Migration[8.0]
  def change
    add_column :vineyard_blocks, :assessment, :string
  end
end
