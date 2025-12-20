class AddNotesToBottlingEvents < ActiveRecord::Migration[8.0]
  def change
    add_column :bottling_events, :notes, :text
  end
end
