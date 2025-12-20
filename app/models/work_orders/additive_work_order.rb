class WorkOrders::AdditiveWorkOrder < WorkOrders::WineBatchWorkOrder
  after_save :update_wine_batch_status, if: :saved_change_to_status?

  private

  def update_wine_batch_status
    return unless status == "completed"
    return unless additives.any? { |a| a.additive_type == "inoculation" }
    return unless workable_type == "WineBatch"

    wine_batch = workable
    return unless wine_batch.state == "pre_fermentation"

    wine_batch.update!(state: "fermentation")
  end
end
