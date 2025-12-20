# SensoryEvaluationWorkOrder
class WorkOrders::SensoryEvaluationWorkOrder < WorkOrder
  validates :workable_type,
    inclusion: { in: [ "WineBatch", "VineyardBlock", "Vessel" ] }

  alias_attribute :wine_batch_id, :workable_id
  alias_attribute :vineyard_block_id, :workable_id
  alias_attribute :vessel_id, :workable_id
  alias_method :wine_batch, :workable
  alias_method :vineyard_block, :workable
  alias_method :vessel, :workable
end
