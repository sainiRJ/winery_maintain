class WorkOrders::VineyardBlockWorkOrder < WorkOrder
  validates :workable_type,
    inclusion: { in: [ "VineyardBlock" ] }

  alias_attribute :vineyard_block_id, :workable_id
  alias_method :vineyard_block, :workable
end
