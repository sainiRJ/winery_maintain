class RecentActivitiesSummaryService
  class Error < StandardError; end

  def initialize(activities)
    @activities = activities
    @llm_service = AnthropicLlmService.new
  end

  def generate_summary
    return "No recent activities to summarize." if @activities.blank?

    prompt = <<~PROMPT
      You are an expert winemaking assistant providing a concise summary of recent winery activity for the CuvAide dashboard. Analyze completed work orders, measurements, transfers, and other production events from the last 7 days to create an engaging activity overview.
      EXAMPLE OUTPUTS
      Active Production Period
      "Busy week with three major transfers completed: moved Cabernet Sauvignon CAB-2024-001 to French oak barrels and transferred two Chardonnay batches to stainless for MLF. Lab results showed excellent progress on primary fermentations with target Brix levels achieved. Team completed 12 work orders including vessel sanitation and temperature adjustments. Successfully resolved slow fermentation issue in Merlot batch through nutrient addition."
      Routine Operations
      "Steady week focused on monitoring and maintenance activities. Team completed daily fermentation checks across 8 active batches with all parameters within target ranges. Finished quarterly barrel inventory and scheduled upcoming racking operations. Received new cooperage delivery and completed vessel cleaning protocols. Lab analysis confirmed MLF completion in three Chardonnay lots, ready for next production phase."
      Harvest Season
      "Intense harvest activity with 2,400 pounds of Pinot Noir processed over the weekend. Created four new wine batches with initial must analysis showing excellent sugar and acid balance. Team executed 15 work orders including destemming, pressing, and tank setup. Completed first punch-downs on fermenting reds and initiated temperature monitoring protocols for optimal extraction."

      Format the response as a JSON object with a single "summary" field containing the activity overview. Do not include markdown formatting or code blocks in your response.

      Recent Activities:
      #{format_activities_for_prompt}
    PROMPT

    begin
      response = ""
      @llm_service.send_message(
        system: prompt,
        history: [ ChatMessages::UserMessage.build(content: "Summarize recent activities.") ]
      ) do |text_delta, text_block, tool_call, done|
        if text_block.present?
          response = text_block
        end
      end

      # Clean the response of any markdown formatting
      cleaned_response = response.strip
      cleaned_response = cleaned_response.sub(/\A```json\s*/i, "")
      cleaned_response = cleaned_response.sub(/\A```\s*/i, "")
      cleaned_response = cleaned_response.sub(/\s*```\z/i, "")

      parsed = JSON.parse(cleaned_response)
      parsed["summary"]
    rescue StandardError => e
      Rails.logger.error("Error generating recent activities summary: #{e.message}")
      "Unable to generate activity summary at this time."
    end
  end

   def self.generate_cached_summary(activities)
    return "No recent activities to summarize." if activities.blank?

    cache_key = "recent_activities_summary:#{generate_cache_key(activities)}"
    cached_summary = Rails.cache.read(cache_key)
    if cached_summary.present?
      Rails.logger.info "Using cached recent activities summary"
      return cached_summary
    end

    service = new(activities)
    summary = service.generate_summary

    Rails.cache.write(cache_key, summary, expires_in: 1.hour)

    summary
  end


  private

  def format_activities_for_prompt
    @activities.map do |activity|
      timestamp = activity[:timestamp].strftime("%Y-%m-%d %H:%M")
      case activity[:type]
      when "work_order"
         "Work Order (#{timestamp}): #{activity[:description]}"
      when "batch_change"
        "Batch Update (#{timestamp}): #{activity[:description]}"
      when "test_result"
        "Measurement (#{timestamp}): #{activity[:description]}"
      when "transfer"
        "Transfer (#{timestamp}): #{activity[:description]}"
      end
    end.join("\n")
  end

  def self.generate_cache_key(activities)
    activity_signature = activities.map do |activity|
      "#{activity[:id]}_#{activity[:type]}_#{activity[:timestamp]&.to_i}"
    end.sort.join("_")

    "activities_#{activity_signature}"
  end
end
