class WorkOrderTransferDetail < ApplicationRecord
  belongs_to :work_order, class_name: 'WorkOrders::TransferWineBatchWorkOrder', foreign_key: 'work_order_id'
  
  enum :transfer_type, { direct: 'direct', topping_off: 'topping_off', rack_and_return: 'rack_and_return' }
  enum :fill_strategy, { sequential: 'sequential', custom: 'custom' }
  
  validates :transfer_type, :fill_strategy, :total_input_volume_liters, :total_output_volume_liters, presence: true
  validates :total_input_volume_liters, :total_output_volume_liters, numericality: { greater_than: 0 }
end
