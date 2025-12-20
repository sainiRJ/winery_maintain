require "test_helper"

class UserTest < ActiveSupport::TestCase
  setup do
    @admin = users(:team_one_admin)
    @member = users(:team_one_member)
    @owner = users(:team_one_owner)
    @team = teams(:team_one)
  end

  test "member_of? returns true for team members" do
    assert @admin.member_of?(@team)
    assert @member.member_of?(@team)
    assert @owner.member_of?(@team)
  end

  test "admin_of? returns true for admins and owners" do
    assert @admin.admin_of?(@team)
    assert @owner.admin_of?(@team)
    assert_not @member.admin_of?(@team)
  end

  test "owner_of? returns true only for owners" do
    assert_not @admin.owner_of?(@team)
    assert @owner.owner_of?(@team)
    assert_not @member.owner_of?(@team)
  end
end
