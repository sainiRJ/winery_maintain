# frozen_string_literal: true

# Service for managing blending draft workflows and finalizing blends.
#
# This service handles the complex process of converting a blending draft
# into a final blending event, including volume calculations, vessel allocation,
# and maintaining complete traceability.
class BlendingDraftService
  # Result of finalizing a blend
  Result = Struct.new(
    :blending_event,     # [BlendingEvent] The event recording the blend details
    :wine_batch,         # [WineBatch] The newly created blended batch
    keyword_init: true
  )

  # Finalizes a blending draft by creating the actual blend
  #
  # @param draft [BlendingDraft] The draft to finalize
  # @param user [User] The user finalizing the blend
  # @return [Result] Created blending event and wine batch
  # @raise [ArgumentError] If validation fails
  # @raise [ActiveRecord::RecordInvalid] If database validation fails
  def finalize_blend(draft, user)
    validate_draft!(draft)

    # Get selected trial option
    selected_option = draft.selected_trial_option
    raise ArgumentError, "No trial option selected" if selected_option.nil?

    # Calculate volumes from percentages and target volume
    # Ensure target_volume_liters is present and > 0
    if draft.target_volume_liters.blank? || draft.target_volume_liters <= 0
      raise ArgumentError, "Target volume is required and must be greater than 0"
    end
    target_volume = draft.target_volume_liters.to_f
    source_volumes = calculate_source_volumes(draft, selected_option, target_volume)

    # Calculate source vessel amounts (sequential fill per varietal)
    source_vessel_amounts = calculate_source_vessel_amounts(draft, selected_option, target_volume)

    # Calculate destination vessel amounts (sequential fill)
    destination_vessel_amounts = calculate_destination_vessel_amounts(draft, target_volume)

    # Get source batches and destination vessels
    source_batches = draft.source_wine_batches.to_a
    destination_vessels = draft.destination_vessels.includes(:vessel).map(&:vessel)

    ApplicationRecord.transaction do
      # Create the new blended batch
      wine_batch = draft.team.wine_batches.create!(
        name: draft.new_blend_name,
        state: draft.new_state || "post_fermentation",
        current_volume_liters: target_volume,
        wine_profile_id: draft.wine_profile_id
      )

      # Create the blending event
      blending_event = BlendingEvent.create!(
        user: user,
        wine_batch: wine_batch,
        output_liters: target_volume,
        blended_at: draft.blend_date_time || Time.current,
        notes: draft.notes
      )

      # Record source batch contributions
      source_batches.zip(source_volumes).each do |batch, volume|
        blending_event.blending_event_batches.create!(
          wine_batch: batch,
          source_volume_liters: volume
        )
      end

      # Update source vessels - remove blend amounts from source vessels
      source_vessel_amounts.each do |vessel_data|
        vessel = vessel_data[:vessel]
        amount_to_take = vessel_data[:blend_amount_liters]
        current_utilization = vessel.utilized_quantity_liters || 0
        new_utilization = [current_utilization - amount_to_take, 0].max

        # Update vessel utilization
        vessel.update!(utilized_quantity_liters: new_utilization)

        # If vessel becomes empty, clear wine batch association
        if new_utilization <= 0.01
          vessel.update!(current_wine_batch_id: nil)
        end
      end

      # Mark source batches as blended, clear their vessels, and zero volume
      source_batches.each do |batch|
        # Only clear vessels that are now empty
        batch.current_vessels.where(utilized_quantity_liters: 0..0.01).update_all(current_wine_batch_id: nil)
        batch.update!(
          state: :blended,
          current_volume_liters: 0
        )
      end

      # Assign destination vessels to new batch
      destination_vessels.each do |vessel|
        vessel.update!(current_wine_batch: wine_batch)
        # Set utilization based on blend amount
        destination_data = destination_vessel_amounts.find { |d| d[:vessel_id] == vessel.id }
        if destination_data
          vessel.update!(utilized_quantity_liters: destination_data[:blend_amount_liters])
        end
      end

      # Mark draft as finalized
      draft.update!(is_draft: false)

      Result.new(
        blending_event: blending_event,
        wine_batch: wine_batch
      )
    end
  end

  # Calculate source vessel amounts using sequential fill logic
  #
  # For each wine varietal:
  # 1. Calculate total_needed = Blend Volume × (Percentage ÷ 100)
  # 2. Sort vessels by volume (largest to smallest)
  # 3. Set remaining_needed = total_needed
  # 4. For each vessel: amount_to_take = MIN(vessel_volume, remaining_needed)
  # 5. Update vessel_remaining and remaining_needed
  # 6. Stop when remaining_needed <= 0
  #
  # @param draft [BlendingDraft] The blending draft
  # @param selected_option [BlendingDraftTrialOption] The selected trial option
  # @param target_volume [Float] Target volume in liters
  # @return [Array<Hash>] Array of vessel data with blend amounts
  def calculate_source_vessel_amounts(draft, selected_option, target_volume)
    result = []
    source_batches = draft.source_wine_batches.includes(:current_vessels).to_a

    # Group vessels by wine batch
    selected_option.trial_percentages.includes(:wine_batch).each do |tp|
      batch = tp.wine_batch
      percentage = tp.percentage
      total_needed = target_volume * (percentage / 100.0)

      # Get all vessels for this batch
      vessels = batch.current_vessels.to_a
      next if vessels.empty?

      # Sort vessels by volume (largest to smallest)
      vessels.sort_by { |v| -(v.utilized_quantity_liters || 0) }

      remaining_needed = total_needed

      vessels.each do |vessel|
        break if remaining_needed <= 0.01 # Allow small floating point differences

        vessel_volume = vessel.utilized_quantity_liters || 0
        amount_to_take = [vessel_volume, remaining_needed].min

        result << {
          vessel_id: vessel.id,
          vessel: vessel,
          wine_batch_id: batch.id,
          blend_amount_liters: amount_to_take,
          vessel_remaining: vessel_volume - amount_to_take,
          percentage: percentage
        }

        remaining_needed -= amount_to_take
      end

      if remaining_needed > 0.01
        raise ArgumentError, "Insufficient volume in batch #{batch.name}. Need #{total_needed.round(2)}L but only have #{(total_needed - remaining_needed).round(2)}L available."
      end
    end

    result
  end

  # Calculate destination vessel amounts using sequential fill
  #
  # Similar to calculate_direct_sequential_distribution in WorkOrdersController
  # Fill destination vessels in order until target volume exhausted
  #
  # @param draft [BlendingDraft] The blending draft
  # @param target_volume [Float] Target volume in liters
  # @return [Array<Hash>] Array of vessel data with blend amounts
  def calculate_destination_vessel_amounts(draft, target_volume)
    distribution = []
    remaining_volume = target_volume.to_f

    destination_vessels = draft.destination_vessels.includes(:vessel).map(&:vessel).sort_by { |v| v.id }

    destination_vessels.each do |vessel|
      break if remaining_volume <= 0.01 # Allow small floating point differences

      # Calculate available capacity (full capacity since vessel should be empty for blending)
      available_capacity = vessel.capacity_liters

      # Calculate volume to assign to this vessel (sequential fill: fill to capacity or remaining volume)
      volume_for_vessel = [remaining_volume, available_capacity].min

      distribution << {
        vessel_id: vessel.id,
        vessel: vessel,
        vessel_name: vessel.name,
        capacity_liters: vessel.capacity_liters,
        current_utilization_liters: 0,
        blend_amount_liters: volume_for_vessel,
        final_utilization_liters: volume_for_vessel,
        is_full: volume_for_vessel >= available_capacity
      }

      remaining_volume -= volume_for_vessel
    end

    if remaining_volume > 0.01
      raise ArgumentError, "Total target volume (#{target_volume}L) exceeds combined destination capacity. Remaining: #{remaining_volume.round(2)}L"
    end

    distribution
  end

  # Calculate maximum blend amount for a draft
  #
  # For each source batch in selected trial option:
  # - maxBlendPerVarietal = availableVolume / (percentage / 100)
  # Return min of all maxBlendPerVarietal values
  #
  # @param draft [BlendingDraft] The blending draft
  # @return [Float] Maximum blend amount in liters
  def max_blend_amount_for_draft(draft)
    return 0 if draft.source_wine_batches.empty?

    selected_option = draft.selected_trial_option
    return 0 if selected_option.nil?

    max_amounts = selected_option.trial_percentages.includes(:wine_batch).map do |tp|
      batch = tp.wine_batch
      available_volume = batch.current_volume_liters || 0
      percentage = tp.percentage
      next 0 if percentage.zero?
      available_volume / (percentage / 100.0)
    end.compact

    max_amounts.min || 0
  end

  private

  def validate_draft!(draft)
    raise ArgumentError, "Draft is already finalized" unless draft.is_draft?
    raise ArgumentError, "Draft name is required" if draft.new_blend_name.blank?
    raise ArgumentError, "At least two source batches required" if draft.source_wine_batches.count < 2
    raise ArgumentError, "No trial option selected" if draft.selected_trial_option.nil?
    
    # Validate target volume is present and > 0
    if draft.target_volume_liters.blank? || draft.target_volume_liters <= 0
      raise ArgumentError, "Target volume is required and must be greater than 0"
    end
    
    raise ArgumentError, "At least one destination vessel required" if draft.destination_vessels.empty?

    # Validate target volume doesn't exceed max
    max_amount = max_blend_amount_for_draft(draft)
    if draft.target_volume_liters > max_amount
      raise ArgumentError, "Target volume (#{draft.target_volume_liters}L) exceeds maximum blend amount (#{max_amount.round(2)}L)"
    end
  end

  def calculate_source_volumes(draft, selected_option, target_volume)
    selected_option.trial_percentages.includes(:wine_batch).map do |tp|
      target_volume * (tp.percentage / 100.0)
    end
  end
end



