class VesselReportService
  # Generates a comprehensive text report for a vessel
  # @param vessel [Vessel] The vessel to generate a report for
  # @return [String] Human-readable text report
  def self.generate(vessel)
    new(vessel).generate
  end

  def initialize(vessel)
    @vessel = vessel
  end

  def generate
    lines = []
    lines << "Vessel REPORT: #{@vessel.name}"
    lines << "=" * 20
    lines << ""

    # Basic information
    lines << "ID: #{@vessel.id}"
    lines << "Type: #{@vessel.vessel_type}"
    lines << "Location: #{@vessel.location}" if @vessel.location.present?
    lines << ""

    # Source information
    lines.concat(source_information)
     lines.concat(completed_work_orders)

    lines.join("\n")
  end

  private

  def source_information
    lines = []
    lines << "SOURCE INFORMATION"
    lines << "------------------"
    lines << "Sourced directly from vessel: #{@vessel.name}"

    lines << "  - Type: #{@vessel.vessel_type}" if @vessel.vessel_type.present?
    lines << "  - Capacity: #{@vessel.capacity_liters} liter" if @vessel.capacity_liters.present?
    lines << "  - Additional Notes: #{@vessel.additional_notes}" if @vessel.additional_notes.present?
    lines << "  - Properties: #{@vessel.properties}" if @vessel.properties.present?
    lines << "  - Ferment: #{@vessel.can_ferment}" if @vessel.can_ferment.present?
    lines << "  - Age: #{@vessel.can_age}" if @vessel.can_age.present?
    lines << "  - Blend: #{@vessel.can_blend}" if @vessel.can_blend.present?
    lines << "  - Store: #{@vessel.can_store}" if @vessel.can_store.present?

    if lines.length == 3 # Only header + separator + name were added
      lines << "  No additional source information available"
    end
      lines << ""
    lines
  end
  def completed_work_orders
  lines = []
  lines << "COMPLETED WORK ORDERS"
  lines << "-------------------"

  # Find completed work orders for this vessel
  work_orders = WorkOrder.where(
    workable_type: "Vessel",
    workable_id: @vessel.id,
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
      when WorkOrders::VesselMaintenanceWorkOrder.name
        "Vessel Maintenance"
      else
        work_order.type.to_s.split("::").last.sub("WorkOrder", "")
      end

      lines << "#{completion_date}: #{work_order.title} [#{type}]#{completer}"
      lines << "  - Description: #{work_order.description}"

      # Add completion notes if present
      if work_order.completion_notes.present?
        lines << "  - Completion Notes: #{work_order.completion_notes}"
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
              lines << "Error extracting content: #{e.message}"
            end
          end
        end
      end
    end
  end

    lines << ""
    lines
  end
end
