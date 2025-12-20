class WorkOrderWineBatch < ApplicationRecord
  belongs_to :work_order, optional: true
  belongs_to :wine_batch
  
  validates :work_order_id, uniqueness: { scope: :wine_batch_id }, allow_blank: true
  validates :old_state, inclusion: { in: WineBatch.states.keys }, allow_nil: true
  validates :future_state, inclusion: { in: WineBatch.states.keys }, allow_nil: true
  
  # Helper methods for state management
  def state_changed?
    old_state.present? && future_state.present? && old_state != future_state
  end
  
  def state_transition_description
    return "No state change" unless state_changed?
    "#{old_state.humanize} → #{future_state.humanize}"
  end
end

class WorkOrderWineBatch < ApplicationRecord
  belongs_to :work_order, optional: true
  belongs_to :wine_batch
  
  validates :work_order_id, uniqueness: { scope: :wine_batch_id }, allow_blank: true
  validates :old_state, inclusion: { in: WineBatch.states.keys }, allow_nil: true
  validates :future_state, inclusion: { in: WineBatch.states.keys }, allow_nil: true
  
  # Helper methods for state management
  def state_changed?
    old_state.present? && future_state.present? && old_state != future_state
  end
  
  def state_transition_description
    return "No state change" unless state_changed?
    "#{old_state.humanize} → #{future_state.humanize}"
  end
end
