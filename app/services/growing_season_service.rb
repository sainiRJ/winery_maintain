class GrowingSeasonService
  # Growing season phases for Northern Hemisphere viticulture
  SEASONS = {
    dormancy: { start_month: 12, end_month: 2, name: "Dormancy" },
    bud_break: { start_month: 3, end_month: 4, name: "Bud Break" },
    flowering: { start_month: 5, end_month: 6, name: "Flowering" },
    fruit_set: { start_month: 6, end_month: 7, name: "Fruit Set" },
    veraison: { start_month: 7, end_month: 8, name: "Veraison" },
    ripening: { start_month: 8, end_month: 10, name: "Ripening" },
    harvest: { start_month: 9, end_month: 11, name: "Harvest" }
  }.freeze

  # Determine the current growing season phase based on date
  # @param date [Date] The date to check (defaults to current date)
  # @return [Symbol] The current growing season phase
  def self.current_phase(date = Date.today)
    month = date.month

    SEASONS.each do |phase, details|
      start_month = details[:start_month]
      end_month = details[:end_month]

      if start_month <= end_month
        # Normal case: phase spans within a year (e.g., March to April)
        return phase if month >= start_month && month <= end_month
      else
        # Wrap-around case: phase spans across year end (e.g., December to February)
        return phase if month >= start_month || month <= end_month
      end
    end

    # Fallback to dormancy if no phase matches
    :dormancy
  end

  # Get the human-readable name for a growing season phase
  # @param phase [Symbol] The growing season phase
  # @return [String] The human-readable name
  def self.phase_name(phase)
    SEASONS[phase]&.dig(:name) || "Unknown"
  end

  # Get seasonal context and guidance for the LLM
  # @param phase [Symbol] The growing season phase
  # @return [String] Seasonal context and guidance
  def self.seasonal_context(phase)
    case phase
    when :dormancy
      "Dormancy phase: Vines are dormant with no active growth. Focus on pruning, equipment maintenance, and planning for the upcoming season."
    when :bud_break
      "Bud break phase: New shoots are emerging. Monitor for frost damage, begin pest monitoring, and manage early canopy development."
    when :flowering
      "Flowering phase: Flowers are blooming and pollination is occurring. Protect from rain during flowering and monitor for disease pressure."
    when :fruit_set
      "Fruit set phase: Flowers are developing into small berries. Focus on canopy management, irrigation scheduling, and pest control."
    when :veraison
      "Veraison phase: Berries are changing color and sugar accumulation begins. Consider leaf removal for sun exposure and monitor for disease."
    when :ripening
      "Ripening phase: Sugar accumulation and flavor development are occurring. Monitor sugar levels, manage canopy, and prepare for harvest."
    when :harvest
      "Harvest phase: Grapes are being picked. Focus on harvest timing, post-harvest vineyard care, and preparation for dormancy."
    else
      "Unknown growing season phase. Consider general vineyard management practices."
    end
  end

  # Get seasonal recommendations focus areas for the LLM
  # @param phase [Symbol] The growing season phase
  # @return [Array<String>] List of focus areas for recommendations
  def self.seasonal_focus_areas(phase)
    case phase
    when :dormancy
      [ "pruning", "equipment maintenance", "soil preparation", "planning" ]
    when :bud_break
      [ "frost protection", "pest monitoring", "shoot management", "early canopy control" ]
    when :flowering
      [ "rain protection", "disease monitoring", "canopy management", "pest control" ]
    when :fruit_set
      [ "canopy management", "irrigation", "pest control", "berry development" ]
    when :veraison
      [ "leaf removal", "disease monitoring", "irrigation", "sun exposure" ]
    when :ripening
      [ "sugar monitoring", "canopy management", "harvest preparation", "disease control" ]
    when :harvest
      [ "harvest timing", "post-harvest care", "equipment preparation", "dormancy preparation" ]
    else
      [ "general vineyard management", "monitoring", "maintenance" ]
    end
  end
end
