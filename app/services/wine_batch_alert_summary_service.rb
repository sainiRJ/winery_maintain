class WineBatchAlertSummaryService
  class Error < StandardError; end

  def initialize(wine_batch)
    @wine_batch = wine_batch
    @llm_service = AnthropicLlmService.new(api_key_type: :assessment)
  end

  def generate_summaries
    generate_fresh_summaries
  end

  # Class method to generate full alerts summary for a collection of batches
  def self.generate_alerts_summary(batches)
    return {
      total_count: 0,
      urgent_count: 0,
      attention_count: 0,
      overall_summary: "No active alerts to summarize.",
      batch_summaries: []
    } if batches.blank?

    llm_service = AnthropicLlmService.new(api_key_type: :assessment)
    error = nil

    # Limit the number of batches for the overall summary to avoid prompt size issues
    max_batches = 10
    batches_for_overall = batches.first(max_batches)

    # Build overall report
    overall_report = batches_for_overall.map do |batch|
      WineBatchReportService.generate(batch)
    end.join("\n\n")

    # Use a dedicated summary prompt for the overall summary
    overall_prompt = <<~PROMPT
      You are an expert winemaking assistant providing a concise summary of all wine batch statuses for the CuvAide dashboard home screen. Analyze all active wine batches and create a compact, action-focused overview.
      Format the response as JSON with:
      - "warnings": array of 1-3 very short bullet points (each <= 18 words).
      - "recommendations": array of 1-3 very short bullet points (each <= 18 words).
      - "overall_markdown": a ready-to-render markdown string containing a concise bullet list combining warnings and recommendations. Keep it short and UI-friendly.
      Avoid preambles, avoid counts, and keep language concise for UI display. The frontend will render these as markdown bullets.

      Reports:
      #{overall_report}
    PROMPT

    overall_summary = nil
    begin
      overall_history = [ ChatMessages::UserMessage.build(content: "Summarize all batch alerts.") ]
      overall_response = ""
      llm_service.send_message(
        system: overall_prompt,
        history: overall_history
      ) do |_, text_block, _, _|
        overall_response << text_block if text_block.present?
      end
      cleaned = extract_json_from_llm_response(overall_response)
      parsed = JSON.parse(cleaned)
      warnings = normalize_summary_field(parsed["warnings"])
      recommendations = normalize_summary_field(parsed["recommendations"])

      overall_summary = format_bullet_summary(warnings, recommendations)
      if overall_summary.blank?
        Rails.logger.warn "LLM returned blank summary, using fallback"
        overall_summary = fallback_overall_summary(batches.size)
      end
    rescue JSON::ParserError => e
      Rails.logger.error("JSON parsing error in overall summary: #{e.message}")
      Rails.logger.error("Raw response: #{overall_response}")
      overall_summary = fallback_overall_summary(batches.size)
    rescue StandardError => e
      Rails.logger.error("Error generating overall summary: #{e.message}")
      error = "LLM failed to generate summary: #{e.message}"
      overall_summary = fallback_overall_summary(batches.size)
    end

    # Generate batch summaries using assessment field directly
    # Convert assessed_at from UTC to team timezone for each batch
    batch_summaries = batches.map do |batch|
      team = batch.team
      team_config = team.ensure_config
      team_timezone = ActiveSupport::TimeZone[team_config.timezone] || ActiveSupport::TimeZone["UTC"]
      assessed_at_utc = batch.assessment.assessed_at
      assessed_at_in_team_tz = assessed_at_utc.in_time_zone(team_timezone).strftime("%Y-%m-%dT%H:%M:%S")
      
      {
        batch_id: batch.id,
        batch_name: batch.name,
        summary: batch.assessment.content,
        status: batch.assessment.status,
        assessed_at: assessed_at_in_team_tz
      }
    end

    response = {
      total_count: batches.size,
      urgent_count: batches.count { |b| b.assessment.status == "urgent" },
      attention_count: batches.count { |b| b.assessment.status == "attention" },
      overall_summary: overall_summary,
      batch_summaries: batch_summaries
    }
    response[:error] = error if error
    response
  end

  # LLM-powered summary with caching
  def self.generate_cached_alerts_summary(batches)
    return {
      total_count: 0,
      urgent_count: 0,
      attention_count: 0,
      overall_summary: "No active alerts to summarize.",
      batch_summaries: []
    } if batches.blank?

    cache_key = "wine_batch_alerts_summary:#{generate_cache_key(batches)}"

    cached_summary = Rails.cache.read(cache_key)

    if cached_summary.present?
      Rails.logger.info "Using cached wine batch alerts summary"
      return cached_summary
    end

    Rails.logger.info "Generating new wine batch alerts summary with LLM"
    summary = generate_alerts_summary(batches)

    Rails.cache.write(cache_key, summary, expires_in: 1.hour)

    summary
  end

  private

  def convert_assessed_at_to_team_timezone(assessed_at_utc, team)
    return nil if assessed_at_utc.blank? || team.blank?
    
    team_config = team.ensure_config
    team_timezone = ActiveSupport::TimeZone[team_config.timezone] || ActiveSupport::TimeZone["UTC"]
    assessed_at_utc.in_time_zone(team_timezone).strftime("%Y-%m-%dT%H:%M:%S")
  end

  def self.extract_json_from_llm_response(response)
    response = response.strip
    if response.start_with?("```")
      response = response.sub(/\A```json\s*/i, "").sub(/\A```\s*/, "").strip
      response = response.sub(/\s*```\z/, "").strip
    end
      if response.include?("{") && response.include?("}")
      start_idx = response.index("{")
      end_idx = response.rindex("}")
      if start_idx && end_idx && start_idx < end_idx
        response = response[start_idx..end_idx]
      end
      end
    response
  end

  def self.extract_summary_field(field)
    if field.is_a?(Array)
      field.join(" ")
    else
      field.to_s
    end
  end

  def self.normalize_summary_field(field)
    case field
    when Array
      field.compact.map { |entry| entry.to_s.strip }.reject(&:blank?)
    else
      value = field.to_s.strip
      value.present? ? [ value ] : []
    end
  end

  def self.format_bullet_summary(warnings, recommendations)
    max_items = 4
    bullets = []

    warnings.first(max_items / 2).each do |warning|
      bullets << "- Warning: #{truncate_bullet(warning)}"
    end

    remaining_slots = max_items - bullets.size
    recommendations.first(remaining_slots).each do |rec|
      bullets << "- Recommendation: #{truncate_bullet(rec)}"
    end

    bullets.join("\n")
  end

  def self.truncate_bullet(text, max_length = 120)
    cleaned = text.to_s.strip
    return cleaned if cleaned.length <= max_length

    "#{cleaned[0, max_length - 1]}…"
  end

  def self.fallback_overall_summary(batch_count)
    "- Monitoring: Active monitoring required for #{batch_count} batch(es) with alerts."
  end

  def self.generate_cache_key(batches)
    batch_signature = batches.map do |batch|
      "#{batch.id}_#{batch.assessment.status}_#{batch.assessment.assessed_at&.to_i}"
    end.sort.join("_")

    "batches_#{batch_signature}"
  end

  def generate_fresh_summaries
    # Use the working generate_alerts_summary method instead of the unused generate_overall_summary
    summary = self.class.generate_alerts_summary([ @wine_batch ])

    # Extract the overall_summary from the result
    overall_summary = summary[:overall_summary]

    {
      total_count: 1,
      urgent_count: @wine_batch.assessment.urgent? ? 1 : 0,
      attention_count: @wine_batch.assessment.attention? ? 1 : 0,
      overall_summary: overall_summary,
      batch_summaries: [ {
        batch_id: @wine_batch.id,
        batch_name: @wine_batch.name,
        summary: @wine_batch.assessment.content,
        status: @wine_batch.assessment.status,
        assessed_at: convert_assessed_at_to_team_timezone(@wine_batch.assessment.assessed_at, @wine_batch.team)
      } ]
    }
  end
end
