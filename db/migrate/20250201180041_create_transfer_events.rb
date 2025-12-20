class CreateTransferEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :transfer_events do |t|
      t.belongs_to :wine_batch,
        null: false,
        foreign_key: true
      t.string :old_wine_batch_state,
        null: false
      t.string :new_wine_batch_state,
        null: false
      t.datetime :transferred_at,
        null: false
      t.decimal :input_liters,
        null: false
      t.decimal :output_liters,
        null: false
      t.text :notes

      t.timestamps
    end
  end
end
