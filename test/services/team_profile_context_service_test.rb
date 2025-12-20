require "test_helper"

class TeamProfileContextServiceTest < ActiveSupport::TestCase
  def setup
    @team = teams(:one)
    @service = TeamProfileContextService.new(@team)
  end

  test "returns empty string when team has no profile" do
    assert_nil @team.profile
    assert_equal "", @service.generate_context
  end

  test "generates context from team profile data" do
    # Create a team profile with some data
    profile = @team.create_profile!
    profile.update!(profile_data: {
      "basic_info" => {
        "winery_name" => "Test Winery"
      },
      "location_terroir" => {
        "state_province" => "California",
        "wine_region_name" => "Napa Valley",
        "ava" => "Rutherford",
        "primary_soil_types" => "Volcanic, Alluvial"
      },
      "winemaking_approach" => {
        "winemaking_philosophies" => ["Organic", "Biodynamic"],
        "experience_level" => "10+ years",
        "irrigate" => "Yes"
      },
      "processing_equipment" => {
        "press_type" => "pneumatic",
        "optical_sorting_machine" => "Yes",
        "crushing_destemming" => "Yes"
      },
      "laboratory_testing" => {
        "testing_methodology" => "Daily Brix and pH, weekly lab analysis"
      },
      "production_details" => {
        "annual_production" => "5K-20K"
      },
      "assistance_priorities" => {
        "assistance_priorities" => ["Fermentation management", "Quality control"]
      }
    })

    context = @service.generate_context

    assert_includes context, "Winery: Test Winery"
    assert_includes context, "Location: California, Napa Valley, Rutherford, Volcanic, Alluvial"
    assert_includes context, "Winemaking: Philosophies: Organic, Biodynamic, Experience: 10+ years, Irrigation: Yes"
    assert_includes context, "Equipment: Press: pneumatic, Optical Sorting: Yes, Crushing/Destemming: Yes"
    assert_includes context, "Testing: Daily Brix and pH, weekly lab analysis"
    assert_includes context, "Production: 5K-20K cases annually"
    assert_includes context, "Focus Areas: Fermentation management, Quality control"
    assert_includes context, "TEAM PROFILE CONTEXT:"
  end

  test "handles other press type correctly" do
    profile = @team.create_profile!
    profile.update!(profile_data: {
      "processing_equipment" => {
        "press_type" => "other",
        "press_type_other" => "Custom hydraulic press"
      }
    })

    context = @service.generate_context
    assert_includes context, "Equipment: Press: Custom hydraulic press"
    refute_includes context, "Press: other"
  end

  test "handles partial profile data gracefully" do
    profile = @team.create_profile!
    profile.update!(profile_data: {
      "basic_info" => {
        "winery_name" => "Partial Winery"
      }
    })

    context = @service.generate_context
    assert_includes context, "Winery: Partial Winery"
    refute_includes context, "Location:"
    refute_includes context, "Winemaking:"
  end

  test "handles empty arrays and nil values" do
    profile = @team.create_profile!
    profile.update!(profile_data: {
      "winemaking_approach" => {
        "winemaking_philosophies" => [],
        "experience_level" => nil,
        "irrigate" => ""
      }
    })

    context = @service.generate_context
    refute_includes context, "Winemaking:"
  end
end
