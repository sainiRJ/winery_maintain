require "test_helper"

class VineyardBlockTest < ActiveSupport::TestCase
  setup do
    @team = teams(:team_one)
    @vineyard_block = VineyardBlock.new(
      team: @team,
      name: "New Block",
      variety: "Cabernet Sauvignon",
      grower: "John Smith",
      vine_spacing: "6x8",
      trellis_system: "VSP",
      sub_ava: "Rutherford",
      micro_ava: "Rutherford Bench",
      soil_type: "Sandy Loam",
      average_vigor: "Medium",
      additional_notes: "Premium vineyard block"
    )
  end

  test "should be valid with only required attributes" do
    minimal_block = VineyardBlock.new(team: @team, name: "Minimal Block")
    assert minimal_block.valid?
  end

  test "should be valid with all attributes" do
    assert @vineyard_block.valid?
  end

  test "should require a team" do
    @vineyard_block.team = nil
    assert_not @vineyard_block.valid?
  end

  test "should require a name" do
    @vineyard_block.name = nil
    assert_not @vineyard_block.valid?
  end

  test "should require a unique name within team scope" do
    @vineyard_block.save!
    duplicate = @vineyard_block.dup
    assert_not duplicate.valid?

    duplicate.team = teams(:team_two)
    assert duplicate.valid?
  end

  test "can save and restore assessment using assessment column" do
    vineyard_block = @team.vineyard_blocks.create!(
      name: "Assessment Test Block",
      variety: "Merlot"
    )

    # Initially no assessment
    assert_nil vineyard_block.assessment

    # Test setting via hash
    vineyard_block.assessment = {
      status: "attention",
      text: "Vineyard needs irrigation; soil moisture is low"
    }
    vineyard_block.save!
    vineyard_block.reload

    # Test assessment is restored correctly
    assert_not_nil vineyard_block.assessment
    assert_equal "attention", vineyard_block.assessment.status
    assert_equal "Vineyard needs irrigation; soil moisture is low", vineyard_block.assessment.content
    assert_not_nil vineyard_block.assessment.assessed_at

    # Test update_assessment method
    vineyard_block.update_assessment(
      status: "urgent",
      text: "Critical: Frost warning detected!"
    )
    vineyard_block.reload

    assert_equal "urgent", vineyard_block.assessment.status
    assert_equal "Critical: Frost warning detected!", vineyard_block.assessment.content

    # Test partial updates
    orig_text = vineyard_block.assessment.content
    orig_time = vineyard_block.assessment.assessed_at
    vineyard_block.update_assessment(status: "ok")
    vineyard_block.reload

    assert_equal "ok", vineyard_block.assessment.status
    assert_equal orig_text, vineyard_block.assessment.content
    assert_not_equal orig_time, vineyard_block.assessment.assessed_at

    # Test helper methods
    assert vineyard_block.assessment.ok?
    assert_not vineyard_block.assessment.attention?
    assert_not vineyard_block.assessment.urgent?

    # Test setting via Assessment object
    new_assessment = VineyardBlock::Assessment.new(
      status: "attention",
      text: "New assessment via object"
    )
    vineyard_block.assessment = new_assessment
    vineyard_block.save!
    vineyard_block.reload

    assert_equal "attention", vineyard_block.assessment.status
    assert_equal "New assessment via object", vineyard_block.assessment.content
  end

  test "assessment column stores data as jsonb" do
    vineyard_block = @team.vineyard_blocks.create!(
      name: "JSONB Test Block",
      variety: "Chardonnay"
    )

    # Set assessment data
    vineyard_block.assessment = {
      status: "ok",
      text: "Vineyard is healthy",
      assessed_at: "2024-01-01T00:00:00Z"
    }
    vineyard_block.save!

    # Verify data is stored as jsonb (not string)
    raw_data = vineyard_block.read_attribute(:assessment)
    assert raw_data.is_a?(Hash)
    assert_equal "ok", raw_data["status"]
    assert_equal "Vineyard is healthy", raw_data["text"]
  end

  test "assessment methods handle nil values correctly" do
    vineyard_block = @team.vineyard_blocks.create!(
      name: "Nil Test Block",
      variety: "Pinot Noir"
    )

    # Test setting nil
    vineyard_block.assessment = nil
    vineyard_block.save!
    vineyard_block.reload

    assert_nil vineyard_block.assessment
    assert_nil vineyard_block.read_attribute(:assessment)
  end
end
