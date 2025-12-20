class WineBatchReportService
  # Generates a comprehensive text report for a wine batch
  # @param wine_batch [WineBatch] The wine batch to generate a report for
  # @return [String] Human-readable text report
  def self.generate(wine_batch)
    new(wine_batch).generate
  end

  def initialize(wine_batch)
    @wine_batch = wine_batch
    # NOTE: We assume a wine batch can only be the result of direct intake or
    # a single level of blending from batches that each had direct intake.
    # This means we don't need to worry about circular references or deeper recursion.
  end

  def generate
    # Log the context being provided for assessment
    Rails.logger.info("=" * 80)
    Rails.logger.info("WINE BATCH ASSESSMENT CONTEXT GENERATED")
    Rails.logger.info("=" * 80)
    Rails.logger.info("Wine Batch: #{@wine_batch.name} (ID: #{@wine_batch.id})")
    Rails.logger.info("State: #{@wine_batch.state}")
    Rails.logger.info("Current Volume: #{@wine_batch.current_volume_liters} liters")

    # Log event counts
    event_counts = {
      intake_events: @wine_batch.intake_event.present? ? 1 : 0,
      transfer_events: @wine_batch.transfer_events.count,
      blending_events_as_source: @wine_batch.resulting_blending_event.present? ? 1 : 0,
      blending_events_as_result: @wine_batch.originating_blending_event.present? ? 1 : 0,
      bottling_events: @wine_batch.bottling_event.present? ? 1 : 0,
      measurements: @wine_batch.measurements.count,
      work_orders: WorkOrder.where(workable_type: "WineBatch", workable_id: @wine_batch.id, status: [ "pending", "in_progress" ]).count
    }

    Rails.logger.info("EVENT CONTEXT:")
    Rails.logger.info("  - Intake Events: #{event_counts[:intake_events]}")
    Rails.logger.info("  - Transfer Events: #{event_counts[:transfer_events]}")
    Rails.logger.info("  - Blending Events (as source): #{event_counts[:blending_events_as_source]}")
    Rails.logger.info("  - Blending Events (as result): #{event_counts[:blending_events_as_result]}")
    Rails.logger.info("  - Bottling Events: #{event_counts[:bottling_events]}")
    Rails.logger.info("  - Measurements: #{event_counts[:measurements]}")
    Rails.logger.info("  - Active Work Orders: #{event_counts[:work_orders]}")
    Rails.logger.info("=" * 80)

    lines = []
    lines << "WINE BATCH REPORT: #{@wine_batch.name}"
    lines << "=" * 20
    lines << ""

    # Basic information
    lines << "ID: #{@wine_batch.id}"
    lines << "State: #{@wine_batch.state}"
    lines << "Current volume: #{@wine_batch.current_volume_liters} liters"
    if @wine_batch.wine_profile
      profile = @wine_batch.wine_profile
      lines << "Wine profile: #{profile.name}"
      lines << "  - Target alcohol: #{profile.target_alcohol_percentage}%"
      lines << "  - Target pH: #{profile.target_ph}"
      if profile.target_body
        lines << "  - Target body: #{profile.target_body}"
      end
      if profile.target_tannin_level
        lines << "  - Target tannin level: #{profile.target_tannin_level}"
      end
      if profile.target_case_production
        lines << " - Target case production: #{profile.target_case_production}"
      end
    end
    lines << ""

    # Source information
    lines.concat(source_information)

    # Events in chronological order
    lines.concat(events_chronology)

    # Measurements in chronological order
    lines.concat(measurements_chronology)

    # Upcoming work orders
    lines.concat(upcoming_work_orders)

    # Active issues
    lines.concat(active_issues)

    # Assessment history
    lines.concat(assessment_history)

    # Sensory evaluation work orders
    lines.concat(sensory_evaluation_information)

    # Sensory evaluation data
    lines.concat(sensory_evaluations_data)
    # Completed work orders with completion notes
    lines.concat(completed_work_orders)

    lines.join("\n")
  end

  private

  def source_information
    lines = []
    lines << "SOURCE INFORMATION"
    lines << "----------------"

    if @wine_batch.intake_event.present?
      # Direct intake from vineyard - simplest case
      intake_event = @wine_batch.intake_event

      vineyard_blocks = intake_event.vineyard_blocks
      if vineyard_blocks.any?
        lines << "Sourced directly from vineyard blocks:"
        vineyard_blocks.each do |vineyard|
          lines << "  - #{vineyard.name}"
          lines << "    - Variety: #{vineyard.variety}" if vineyard.variety
          lines << "    - Grower: #{vineyard.grower}" if vineyard.grower
          lines << "    - Sub AVA: #{vineyard.sub_ava}" if vineyard.sub_ava
          lines << "    - Soil type: #{vineyard.soil_type}" if vineyard.soil_type
        end
      elsif intake_event.vineyard_block.present?
        vineyard = intake_event.vineyard_block
        lines << "Sourced directly from vineyard block: #{vineyard.name}"
        lines << "  - Variety: #{vineyard.variety}" if vineyard.variety
        lines << "  - Grower: #{vineyard.grower}" if vineyard.grower
        lines << "  - Sub AVA: #{vineyard.sub_ava}" if vineyard.sub_ava
        lines << "  - Soil type: #{vineyard.soil_type}" if vineyard.soil_type
      else
        lines << "Sourced from vineyard (no specific blocks identified)"
      end

      lines << "  - Intake quantity: #{intake_event.quantity_kg} kg"
      lines << "  - Vintage year: #{intake_event.vintage_year}"
    elsif @wine_batch.originating_blending_event.present?
      # Blend of multiple batches, all of which must be from direct intake
      # (per our assumption)
      lines << "This is a blend of the following vineyard sources:"
      blend_event = @wine_batch.originating_blending_event
      total_volume = blend_event.output_liters

      blend_event.blending_event_batches.each do |contribution|
        source_batch = contribution.wine_batch
        percentage = (contribution.source_volume_liters / total_volume * 100).round(1)

        # Since we assume the source batch must have a direct intake:
        intake = source_batch.intake_event
        if intake
          vineyard_blocks = intake.vineyard_blocks
          if vineyard_blocks.any?
            vineyard_blocks.each do |vineyard|
              lines << "  - #{vineyard.name} (#{percentage}%):"
              lines << "    - Variety: #{vineyard.variety}" if vineyard.variety
              lines << "    - Grower: #{vineyard.grower}" if vineyard.grower
              lines << "    - Vintage: #{intake.vintage_year}"
              lines << "    - Volume contribution: #{contribution.source_volume_liters} liters"
            end
          elsif intake.vineyard_block.present?
            vineyard = intake.vineyard_block
            lines << "  - #{vineyard.name} (#{percentage}%):"
            lines << "    - Variety: #{vineyard.variety}" if vineyard.variety
            lines << "    - Grower: #{vineyard.grower}" if vineyard.grower
            lines << "    - Vintage: #{intake.vintage_year}"
            lines << "    - Volume contribution: #{contribution.source_volume_liters} liters"
          else
            lines << "  - #{source_batch.name} (#{percentage}% - no vineyard blocks identified)"
            lines << "    - Vintage: #{intake.vintage_year}"
            lines << "    - Volume contribution: #{contribution.source_volume_liters} liters"
          end
        else
          # This shouldn't happen based on our assumption, but handling it gracefully
          lines << "  - #{source_batch.name} (#{percentage}% - no vineyard information available)"
        end
      end
    else
      lines << "No source information available"
    end

    lines << ""
    lines
  end

  def events_chronology
    lines = []
    lines << "CHRONOLOGY OF EVENTS"
    lines << "-------------------"

    # Collect all events
    events = []

    # Intake event
    if @wine_batch.intake_event.present?
      events << {
        type: "Intake",
        date: @wine_batch.intake_event.created_at,
        event: @wine_batch.intake_event
      }
    end

    # Transfer events
    @wine_batch.transfer_events.each do |event|
      events << {
        type: "Transfer",
        date: event.transferred_at,
        event: event
      }
    end

    # Blending events (as source)
    if @wine_batch.resulting_blending_event.present?
      events << {
        type: "Blended Into",
        date: @wine_batch.resulting_blending_event.blended_at,
        event: @wine_batch.resulting_blending_event
      }
    end

    # Blending event (as result)
    if @wine_batch.originating_blending_event.present?
      events << {
        type: "Blended From",
        date: @wine_batch.originating_blending_event.blended_at,
        event: @wine_batch.originating_blending_event
      }
    end

    # Bottling event
    if @wine_batch.bottling_event.present?
      events << {
        type: "Bottling",
        date: @wine_batch.bottling_event.bottled_at,
        event: @wine_batch.bottling_event
      }
    end

    # Sort events by date
    events.sort_by! { |event| event[:date] }

    if events.empty?
      lines << "No events recorded"
    else
      events.each do |event_data|
        lines << "#{event_data[:date].strftime('%Y-%m-%d %H:%M')}: #{event_data[:type]}"

        case event_data[:type]
        when "Intake"
          intake = event_data[:event]
          vineyard_blocks = intake.vineyard_blocks
          if vineyard_blocks.any?
            vineyard_names = vineyard_blocks.map(&:name).join(", ")
            lines << "  - Vineyard blocks: #{vineyard_names}"
          elsif intake.vineyard_block.present?
            lines << "  - Vineyard: #{intake.vineyard_block.name}"
          else
            lines << "  - Vineyard: (no specific blocks identified)"
          end
          lines << "  - Quantity: #{intake.quantity_kg} kg / #{intake.quantity_liters} liters"
          lines << "  - Vintage: #{intake.vintage_year}"
          lines << "  - Initial vessels: #{intake.vessels.map(&:name).join(', ')}"
        when "Transfer"
          transfer = event_data[:event]

          lines << "  - Transfer type: #{transfer.transfer_type}" if transfer.respond_to?(:transfer_type)
          lines << "  - Transferred at: #{transfer.transferred_at.strftime('%Y-%m-%d %H:%M')}"

          input_liters = transfer.try(:input_liters)&.to_f
          output_liters = transfer.try(:output_liters)&.to_f
          loss_liters = transfer.try(:volume_loss)&.to_f

          if loss_liters.nil? && input_liters && output_liters
            loss_liters = (input_liters - output_liters).round(2)
          end
          lines << "  - Total input volume: #{input_liters} liters" if input_liters
          lines << "  - Total output volume: #{output_liters} liters" if output_liters
          lines << "  - Volume loss: #{loss_liters} liters" if loss_liters
          lines << "  - Notes: #{transfer.notes}" if transfer.respond_to?(:notes) && transfer.notes.present?

          # From transfer_event_wine_batches table: list source wine batches and their state changes
          if transfer.transfer_event_wine_batches.any?
            lines << "  - Source wine batches (old_state -> new_state):"
            transfer.transfer_event_wine_batches.includes(:wine_batch).each do |r|
              wb = r.wine_batch
              lines << "    - #{wb&.name || 'Unknown'} (ID: #{wb&.id || 'N/A'}) - #{r.old_state} -> #{r.new_state}"
            end
          end

          # From transfer_event_vessels table: group by role and show per-vessel transfer_volume_liters
          tev_records = transfer.transfer_event_vessels.includes(:vessel)
          if tev_records.any?
            lines << "  - Vessels involved:"
            vessels_by_role = tev_records.group_by(&:role)

            %w[source destination temporary].each do |role|
              next unless vessels_by_role[role]
              lines << "    #{role.titleize} vessels:"
              vessels_by_role[role].each do |rec|
                vessel_name = rec.vessel&.name || 'Unknown'
                transfer_volume = rec.transfer_volume_liters || 0
                lines << "      - #{vessel_name}: #{transfer_volume} liters"
              end
            end
          end
        when "Blended Into"
          blend = event_data[:event]
          result_batch = blend.wine_batch
          lines << "  - Blended into: #{result_batch.name}"
          contribution = blend.blending_event_batches.find_by(wine_batch_id: @wine_batch.id)
          percentage = (contribution.source_volume_liters / blend.output_liters * 100).round(1)
          lines << "  - Contribution: #{contribution.source_volume_liters} liters (#{percentage}% of blend)"
        when "Blended From"
          blend = event_data[:event]
          lines << "  - Sources: #{blend.source_wine_batches.map(&:name).join(', ')}"
          lines << "  - Total volume: #{blend.output_liters} liters"
        when "Bottling"
          bottling = event_data[:event]
          lot = bottling.bottling_lot
          lines << "  - Lot: #{lot.name}"
          lines << "  - Bottles: #{lot.bottle_count} × #{lot.bottle_capacity_ml}ml"
          lines << "  - Total: #{(lot.bottle_count * lot.bottle_capacity_ml / 1000.0).round(1)} liters"
          lines << "  - Wine profile: #{lot.wine_profile.name}"
        end
      end
    end

    lines << ""
    lines
  end

  def measurements_chronology
    lines = []
    lines << "MEASUREMENTS"
    lines << "------------"

    measurements = @wine_batch.measurements.order(measured_at: :asc)

    if measurements.empty?
      lines << "No measurements recorded"
    else
      measurements.each do |measurement|
        lines << "#{measurement.measured_at.strftime('%Y-%m-%d %H:%M')}: Measured by #{measurement.user.name} (Measurement ID: #{measurement.id})"

        measurement.measurements.each do |key, value|
          measurement_type = MeasurementType.find(key)
          if measurement_type
            lines << "  - #{measurement_type.description}: #{value} #{measurement_type.unit}"
          else
            lines << "  - #{key}: #{value}"
          end
        end

        lines << "  - Notes: #{measurement.notes}" if measurement.notes.present?
        lines << "  - Work Order ID: #{measurement.work_order_id}" if measurement.work_order_id.present?
      end
    end

    lines << ""
    lines
  end

  def upcoming_work_orders
    lines = []
    lines << "UPCOMING WORK ORDERS"
    lines << "------------------"

    # Find work orders for this wine batch that are not completed or cancelled
    work_orders = WorkOrder.where(
      workable_type: "WineBatch",
      workable_id: @wine_batch.id,
      status: [ "pending", "in_progress" ]
    ).order(target_date: :asc).limit(10)

    if work_orders.empty?
      lines << "No upcoming work orders"
    else
      work_orders.each do |work_order|
        target_date = work_order.target_date.strftime("%Y-%m-%d")
        assignee = work_order.assignee ? " (Assigned to: #{work_order.assignee.name})" : ""

        # Type without full namespace
        type = case work_order.type
        when WorkOrders::MeasurementWorkOrder.name
          "Measurement"
        when WorkOrders::TransferWineBatchWorkOrder.name
          "Transfer"
        when WorkOrders::BottleWineBatchWorkOrder.name
          "Bottling"
        when WorkOrders::WineBatchWorkOrder.name
          "Wine Batch"
        when WorkOrders::AdditiveWorkOrder.name
          "Additive"
        else
          work_order.type.to_s.split("::").last.sub("WorkOrder", "")
        end

        lines << "#{target_date}: #{work_order.title} [#{type}]#{assignee} (Work Order ID: #{work_order.id})"
        lines << "  - Status: #{work_order.status.titleize}"
        lines << "  - Description: #{work_order.description}"

        # Add special details based on work order type
        if work_order.is_a?(WorkOrders::MeasurementWorkOrder) && work_order.details["required_measurements"].present?
          measurement_names = work_order.details["required_measurements"].map do |m_type|
            type = MeasurementType.find(m_type)
            type ? type.description : m_type
          end
          lines << "  - Required measurements: #{measurement_names.join(', ')}"
        end

        # Add special details for Additive Work Orders
        if work_order.is_a?(WorkOrders::AdditiveWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Additive: #{details['additive_type']} - #{details['additive_amount']} #{details['additive_unit']}"
        end

        # Add special details for Sensory Evaluation Work Orders
        if work_order.is_a?(WorkOrders::SensoryEvaluationWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Sensory: #{details['taste']} | #{details['smell']} | #{details['appearance']}"
          lines << "  - Touch: #{details['touch']}" if details["touch"].present?
        end
      end
    end

    lines << ""
    lines
  end
    def sensory_evaluation_information
    lines = []
    lines << "SENSORY EVALUATION WORK ORDERS"
    lines << "----------------------------"

    sensory_work_orders = @wine_batch.team.work_orders
      .where(workable: @wine_batch, type: "WorkOrders::SensoryEvaluationWorkOrder")
      .where.not(details: {})
      .order(created_at: :desc)

    if sensory_work_orders.any?
      sensory_work_orders.each do |work_order|
        target_date = work_order.target_date.strftime("%Y-%m-%d")
        assignee = work_order.assignee ? " (Assigned to: #{work_order.assignee.name})" : ""

        lines << "#{target_date}: #{work_order.title}#{assignee}"
        lines << "  - Status: #{work_order.status.titleize}"
        lines << "  - Description: #{work_order.description}"

        if work_order.details.present?
          details = work_order.details
          lines << "  - Sensory: #{details['taste']} | #{details['smell']} | #{details['appearance']}"
          lines << "  - Touch: #{details['touch']}" if details["touch"].present?
        end
        lines << ""
      end
    else
      lines << "No sensory evaluation work orders"
    end

    lines << ""
    lines
  end

  def sensory_evaluations_data
    lines = []
    lines << "SENSORY EVALUATIONS"
    lines << "------------------"

    # Get actual sensory evaluations (not work orders)
    sensory_evaluations = @wine_batch.team.sensory_evaluations
      .where(evaluable: @wine_batch)
      .includes(:user)
      .order(evaluated_at: :desc)
      .limit(10)

    if sensory_evaluations.any?
      sensory_evaluations.each do |evaluation|
        evaluated_date = evaluation.evaluated_at.strftime("%Y-%m-%d")
        evaluator = evaluation.user ? evaluation.user.name : "Unknown"

        lines << "#{evaluated_date} (by #{evaluator}):"

        # Show evaluation details
        if evaluation.evaluations.present?
          evaluation.evaluations.each do |type, value|
            if value.present? && value != "N/A"
              lines << "  - #{type.capitalize}: #{value}"
            end
          end
        end

        if evaluation.notes.present?
          lines << "  - Notes: #{evaluation.notes}"
        end

        lines << ""
      end
    else
      lines << "No sensory evaluations recorded"
    end

    lines << ""
    lines
  end
   def completed_work_orders
    lines = []
    lines << "COMPLETED WORK ORDERS"
    lines << "-------------------"

    # Find completed work orders for this wine batch
    work_orders = WorkOrder.where(
      workable_type: "WineBatch",
      workable_id: @wine_batch.id,
      status: "completed"
    ).includes(:completer, :work_order_attachments).order(completion_date: :desc).limit(20)

    if work_orders.empty?
      lines << "No completed work orders"
    else
      work_orders.each do |work_order|
        completion_date = work_order.completion_date&.strftime("%Y-%m-%d %H:%M") || "Unknown"
        completer = work_order.completer ? " by #{work_order.completer.name}" : ""

        # Type without full namespace
        type = case work_order.type
        when WorkOrders::MeasurementWorkOrder.name
          "Measurement"
        when WorkOrders::TransferWineBatchWorkOrder.name
          "Transfer"
        when WorkOrders::BottleWineBatchWorkOrder.name
          "Bottling"
        when WorkOrders::AdditiveWorkOrder.name
          "Additive"
        when WorkOrders::SensoryEvaluationWorkOrder.name
          "Sensory Evaluation"
        else
          work_order.type.to_s.split("::").last.sub("WorkOrder", "")
        end

        lines << "#{completion_date}: #{work_order.title} [#{type}]#{completer} (Work Order ID: #{work_order.id})"
        lines << "  - Description: #{work_order.description}"

        # Add completion notes if present
        if work_order.completion_notes.present?
          lines << "  - Completion Notes: #{work_order.completion_notes}"
        end

        # Add special details based on work order type
        if work_order.is_a?(WorkOrders::MeasurementWorkOrder) && work_order.details["required_measurements"].present?
          measurement_names = work_order.details["required_measurements"].map do |m_type|
            type = MeasurementType.find(m_type)
            type ? type.description : m_type
          end
          lines << "  - Required measurements: #{measurement_names.join(', ')}"
        elsif work_order.is_a?(WorkOrders::AdditiveWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Additive: #{details['additive_amount']} #{details['additive_unit']} #{details['additive_type']}" if details["additive_amount"].present?
        elsif work_order.is_a?(WorkOrders::SensoryEvaluationWorkOrder) && work_order.details.present?
          details = work_order.details
          lines << "  - Taste: #{details['taste']}" if details["taste"].present?
          lines << "  - Smell: #{details['smell']}" if details["smell"].present?
          lines << "  - Appearance: #{details['appearance']}" if details["appearance"].present?
          lines << "  - Touch: #{details['touch']}" if details["touch"].present?
        end

        # Add attachment information
        photos = work_order.work_order_attachments.where(file_type: "photo")
        documents = work_order.work_order_attachments.where(file_type: "document")
        if photos.any? || documents.any?
          lines << "  - Attachments:"
          lines << "    - Photos: #{photos.count} photo(s)" if photos.any?
          lines << "    - Documents: #{documents.count} document(s)" if documents.any?

          if documents.any?
            lines << "    - Document Content:"
            documents.each do |document|
              lines << "      - #{document.original_filename}: #{document.caption}"
              begin
                extractor = DocumentTextExtractorService.new(document)
                text_chunks = extractor.extract_text_chunks(max_chunk_size: 2000)
                text_chunks.each_with_index do |chunk, index|
                  lines << "        Chunk #{index + 1}: #{chunk.truncate(500)}"
                end
              rescue => e
                lines << "        Error extracting content: #{e.message}"
              end
            end
          end
        end
      end
    end

    lines << ""
    lines
  end

  def active_issues
    lines = []
    lines << "ACTIVE ISSUES"
    lines << "============="

    # Get active (open) issues for this wine batch
    active_issues = @wine_batch.assessment_issues.open
      .includes(:created_by_assessment)
      .order(created_at: :desc)

    if active_issues.empty?
      lines << "No active issues"
    else
      active_issues.each do |issue|
        created_date = issue.created_at.strftime("%Y-%m-%d %H:%M")

        lines << "Issue ID: #{issue.id} - #{created_date}: #{issue.description}"
        lines << "  - Status: #{issue.issue_status.titleize}"
        lines << "  - Severity: #{issue.severity.titleize}"
        lines << "  - Age: #{((Time.current - issue.created_at) / 1.day).round(1)} days"

        # Show which assessment created this issue
        if issue.created_by_assessment
          assessment = issue.created_by_assessment
          lines << "  - Created by Assessment ID: #{assessment.id} (#{assessment.assessed_at.strftime('%Y-%m-%d %H:%M')})"
          lines << "  - Assessment Status: #{assessment.status.titleize}"
        end

        lines << ""
      end
    end

    lines << ""
    lines
  end

  def assessment_history
    lines = []
    lines << "ASSESSMENT HISTORY"
    lines << "=================="

    # Get all assessments for this wine batch in chronological order (oldest first)
    assessments = @wine_batch.assessments
      .includes(:user, :created_issues, :resolved_issues, :previous_assessment)
      .order(assessed_at: :asc)

    if assessments.empty?
      lines << "No assessments recorded"
    else
      # Track active issues across assessments to show flow
      active_issues_tracker = {}

      assessments.each_with_index do |assessment, index|
        assessed_date = assessment.assessed_at.strftime("%Y-%m-%d %H:%M")
        assessor = assessment.user ? assessment.user.name : "System"

        lines << "Assessment ID: #{assessment.id} - #{assessed_date} (by #{assessor})"
        lines << "  - Status: #{assessment.status.titleize}"

        # Show assessment progression
        if assessment.previous_assessment
          lines << "  - Previous Assessment ID: #{assessment.previous_assessment.id} (#{assessment.previous_assessment.assessed_at.strftime('%Y-%m-%d %H:%M')})"
        else
          lines << "  - Previous Assessment: Initial assessment"
        end

        lines << "  - Content: #{assessment.content}"

        # Show issues created by this assessment and track them
        if assessment.created_issues.any?
          lines << "  - Issues Created:"
          assessment.created_issues.each do |issue|
            created_date = issue.created_at.strftime("%Y-%m-%d %H:%M")
            lines << "    - Issue ID: #{issue.id} - #{created_date}: #{issue.description} (#{issue.severity.titleize})"
            active_issues_tracker[issue.id] = {
              description: issue.description,
              severity: issue.severity,
              created_by: assessment.id,
              created_at: assessment.assessed_at
            }
          end
        end

        # Show issues resolved by this assessment and remove from tracker
        if assessment.resolved_issues.any?
          lines << "  - Issues Resolved:"
          assessment.resolved_issues.each do |issue|
            resolved_date = issue.resolved_at&.strftime("%Y-%m-%d %H:%M") || "Unknown"
            lines << "    - Issue ID: #{issue.id} - #{resolved_date}: #{issue.description} (#{issue.issue_status.titleize})"

            # Show resolution details if available
            if issue.resolution_reason.present?
              lines << "      - Resolution Reason: #{issue.resolution_reason}"
            end
            if issue.resolution_evidence.present?
              lines << "      - Resolution Evidence: #{issue.resolution_evidence}"
            end
            if issue.resolved_by_assessment
              lines << "      - Resolved by Assessment ID: #{issue.resolved_by_assessment.id} (#{issue.resolved_by_assessment.assessed_at.strftime('%Y-%m-%d %H:%M')})"
            end

            active_issues_tracker.delete(issue.id)
          end
        end

        # Show current active issues after this assessment
        if active_issues_tracker.any?
          lines << "  - Active Issues After This Assessment:"
          active_issues_tracker.each do |issue_id, issue_data|
            created_date = issue_data[:created_at].strftime("%Y-%m-%d %H:%M")
            lines << "    - Issue ID: #{issue_id} - #{created_date}: #{issue_data[:description]} (#{issue_data[:severity].titleize}) - Created by Assessment ID: #{issue_data[:created_by]}"
          end
        else
          lines << "  - Active Issues After This Assessment: None"
        end

        lines << ""
      end

      # Show final summary of assessment flow
      lines << "ASSESSMENT FLOW SUMMARY"
      lines << "----------------------"
      lines << "Total Assessments: #{assessments.count}"
      lines << "Issues Created: #{assessments.sum { |a| a.created_issues.count }}"
      lines << "Issues Resolved: #{assessments.sum { |a| a.resolved_issues.count }}"
      lines << "Currently Active Issues: #{active_issues_tracker.count}"

      if active_issues_tracker.any?
        lines << "Remaining Active Issues:"
        active_issues_tracker.each do |issue_id, issue_data|
          created_date = issue_data[:created_at].strftime("%Y-%m-%d %H:%M")
          lines << "  - Issue ID: #{issue_id} - #{created_date}: #{issue_data[:description]} (Created by Assessment ID: #{issue_data[:created_by]})"
        end
      end
    end

    lines << ""
    lines
  end
end
