class WorkOrders::WineBatchWorkOrder < WorkOrder
  validates :workable_type,
    inclusion: { in: [ "WineBatch", "VineyardBlock" ] }

  alias_attribute :wine_batch_id, :workable_id
  alias_attribute :vineyard_block_id, :workable_id
  alias_method :wine_batch, :workable
  alias_method :vineyard_block, :workable
end
