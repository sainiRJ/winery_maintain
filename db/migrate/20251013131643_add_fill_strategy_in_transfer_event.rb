class AddFillStrategyInTransferEvent < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:transfer_events, :fill_strategy)
      add_column :transfer_events, :fill_strategy, :string, null: false, default: 'sequential'
      add_index :transfer_events, :fill_strategy
    end
  end
end
