class CreateAdditives < ActiveRecord::Migration[8.0]
  def change
    create_table :additives do |t|
      t.references :work_order, null: false, foreign_key: true
      t.string :additive_type
      t.string :additive_unit
      t.float :additive_amount
      t.string :status

      t.timestamps
    end
  end
end
