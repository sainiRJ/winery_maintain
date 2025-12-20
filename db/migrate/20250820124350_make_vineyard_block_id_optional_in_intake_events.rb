class MakeVineyardBlockIdOptionalInIntakeEvents < ActiveRecord::Migration[8.0]
  def change
    change_column_null :intake_events, :vineyard_block_id, true
  end
end
