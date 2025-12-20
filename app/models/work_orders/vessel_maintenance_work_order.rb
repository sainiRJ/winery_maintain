class WorkOrders::VesselMaintenanceWorkOrder < WorkOrder
  validates :workable_type,
    inclusion: { in: [ "Vessel" ] }

  alias_attribute :vessel_id, :workable_id
  alias_method :vessel, :workable
end
