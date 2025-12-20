class WorkOrders::TransferWineBatchWorkOrder < WorkOrder
  has_one :work_order_transfer_detail, dependent: :destroy, foreign_key: 'work_order_id'
  has_many :work_order_transfer_vessels, dependent: :destroy, foreign_key: 'work_order_id'
  has_many :work_order_wine_batches, dependent: :destroy, foreign_key: 'work_order_id'
  
  has_many :source_vessels, -> { source }, through: :work_order_transfer_vessels, source: :vessel
  has_many :destination_vessels, -> { destination }, through: :work_order_transfer_vessels, source: :vessel
  has_many :wine_batches, through: :work_order_wine_batches, source: :wine_batch
  
  
  delegate :transfer_type, :fill_strategy, :total_input_volume_liters, 
           :total_output_volume_liters, :volume_loss, :notes, to: :work_order_transfer_detail, allow_nil: true
  
  
  private
  
end
