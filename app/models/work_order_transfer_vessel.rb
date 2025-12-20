class WorkOrderTransferVessel < ApplicationRecord
  belongs_to :work_order, class_name: 'WorkOrders::TransferWineBatchWorkOrder', optional: true
  belongs_to :vessel
  belongs_to :wine_batch, optional: true
  
  validates :role, inclusion: { in: %w[source destination temporary] }
  validates :volume_liters, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :final_utilization, numericality: { greater_than_or_equal_to: 0, allow_nil: true }, 
            presence: { if: :destination? }
  validates :vessel_id, uniqueness: { scope: [:work_order_id, :role] }, allow_blank: true
  
  scope :source, -> { where(role: 'source') }
  scope :destination, -> { where(role: 'destination') }
  scope :temporary, -> { where(role: 'temporary') }
  scope :completed, -> { where(is_completed: true) }
  
  private
  
  def destination?
    role == 'destination'
  end
end
