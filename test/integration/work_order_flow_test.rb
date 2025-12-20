require "test_helper"

class WorkOrderFlowTest < ActionDispatch::IntegrationTest
  def setup
    @headers = {}
  end

  test "work order flow with transfer" do
    # MARK: Step 1 - Create user via OAuth simulation
    stub_request(:post, GithubAuthService::ACCESS_TOKEN_URL)
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          access_token: "gho_test",
          token_type: "bearer",
          scope: "user:email"
        }.to_json
      )

    stub_request(:get, GithubAuthService::USER_INFO_URL)
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          id: 12345,
          email: "winemaker@example.com",
          name: "Test Winemaker",
          login: "winemaker"
        }.to_json
      )

    # Authenticate via GitHub OAuth
    make_request(
      :post,
      provider_auth_url(provider: "github"),
      params: { code: "test_code" }
    )
    assert_response :success

    # Store JWT token for subsequent requests
    token = response.parsed_body["token"]
    @headers["Authorization"] = "Bearer #{token}"

    # MARK: Step 2 - Create a team
    make_request(
      :post,
      teams_url,
      params: { team: { name: "Test Winery" } },
      headers: @headers
    )
    assert_response :success
    team = response.parsed_body
    team_id = team["id"]

    # MARK: Step 3 - Create vineyard block
    make_request(
      :post,
      team_vineyard_blocks_url(team_id),
      params: {
        vineyard_block: {
          name: "Block A - Cabernet",
          variety: "Cabernet Sauvignon",
          grower: "Smith Family",
          vine_spacing: "6x8",
          trellis_system: "VSP",
          soil_type: "Rocky loam"
        }
      },
      headers: @headers
    )
    assert_response :success
    vineyard_block = response.parsed_body
    vineyard_block_id = vineyard_block["id"]

    # MARK: Step 4 - Create vessels
    # Fermentation tank
    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Tank F1",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000,
          location: "Fermentation Room",
          can_ferment: true,
          can_age: false,
          can_blend: false,
          can_store: false,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    tank = response.parsed_body
    tank_id = tank["id"]

    # Aging barrel
    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Barrel A1",
          vessel_type: "oak_barrel",
          capacity_liters: 225,
          location: "Barrel Room",
          can_ferment: false,
          can_age: true,
          can_blend: false,
          can_store: false,
          properties: {
            oak_type: "French",
            cooper: "Seguin Moreau"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    barrel = response.parsed_body
    barrel_id = barrel["id"]

    # MARK: Step 5 - Create wine profile
    make_request(
      :post,
      team_wine_profiles_url(team_id),
      params: {
        wine_profile: {
          name: "Reserve Cabernet",
          description: "Premium Cabernet Sauvignon",
          target_alcohol_percentage: 14.5,
          target_ph: 3.6,
          target_total_acidity_g_per_l: 6.0,
          target_residual_sugar_g_per_l: 0.2,
          target_tannin_level: "high",
          target_body: "full",
          target_oak_influence: "heavy",
          target_aging_months: 24
        }
      },
      headers: @headers
    )
    assert_response :success
    wine_profile = response.parsed_body
    wine_profile_id = wine_profile["id"]

    # MARK: Step 6 - Create intake event
    make_request(
      :post,
      team_intake_events_url(team_id),
      params: {
        intake_event: {
          vineyard_block_id: vineyard_block_id,
          vintage_year: Time.current.year,
          quantity_kg: 1000,
          quantity_liters: 750,
          name: "2024 Reserve Cabernet",
          vessel_ids: [ tank_id ]
        }
      },
      headers: @headers
    )
    assert_response :success
    intake = response.parsed_body
    wine_batch_id = intake["wine_batch"]["id"]

    # Assign wine profile to batch
    make_request(
      :patch,
      team_wine_batch_url(team_id, wine_batch_id),
      params: {
        wine_batch: {
          wine_profile_id: wine_profile_id
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Step 7 - Create transfer work order
    make_request(
      :post,
      team_work_orders_url(team_id),
      params: {
        work_order: {
          type: "transfer_wine_batch",
          title: "Transfer to Barrel",
          description: "Move wine to barrel for aging",
          target_date: 1.day.from_now,
          wine_batch_id: wine_batch_id
        }
      },
      headers: @headers
    )
    assert_response :created
    work_order = response.parsed_body
    work_order_id = work_order["id"]

    # MARK: Step 8 - Perform transfer
    make_request(
      :post,
      team_transfer_events_url(team_id),
      params: {
        transfer_event: {
          wine_batch_id: wine_batch_id,
          destination_vessel_ids: [ barrel_id ],
          new_wine_batch_state: "aging",
          input_liters: 750,
          output_liters: 745,
          notes: "Moving to barrel for aging",
          work_order_id: work_order_id
        }
      },
      headers: @headers
    )
    assert_response :created

    # MARK: Step 9 - Verify work order completion
    make_request(
      :get,
      team_work_order_url(team_id, work_order_id),
      headers: @headers
    )
    assert_response :success
    final_work_order = response.parsed_body

    assert_equal "completed", final_work_order["status"]
    assert_equal "winemaker@example.com", final_work_order["completer"]["email"]
  end

  def make_request(method, path, **opts)
    send(method, path, **opts)
  end
end
