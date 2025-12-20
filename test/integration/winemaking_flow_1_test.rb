require "test_helper"

class WinemakingFlow1Test < ActionDispatch::IntegrationTest
  # Note: This test intentionally avoids fixtures to validate the complete flow
  # through the public API

  def setup
    # Store headers for later requests after authentication
    @headers = {}
  end

  test "complete winemaking flow" do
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

    # MARK: Step 3 - Create wine profile for later use
    make_request(
      :post,
      team_wine_profiles_url(team_id),
      params: {
        wine_profile: {
          name: "Bordeaux Blend",
          description: "Classic Left Bank style blend",
          target_alcohol_percentage: 14.0,
          target_ph: 3.6,
          target_total_acidity_g_per_l: 6.2,
          target_residual_sugar_g_per_l: 0.5,
          target_tannin_level: "high",
          target_body: "full",
          target_oak_influence: "heavy",
          target_aging_months: 18
        }
      },
      headers: @headers
    )
    assert_response :success
    wine_profile = response.parsed_body
    wine_profile_id = wine_profile["id"]

    # MARK: Step 4 - Create vineyard blocks
    #
    # Cab block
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
    cab_block = response.parsed_body
    cab_block_id = cab_block["id"]

    # Merlot block
    make_request(
      :post,
      team_vineyard_blocks_url(team_id),
      params: {
        vineyard_block: {
          name: "Block B - Merlot",
          variety: "Merlot",
          grower: "Smith Family",
          vine_spacing: "6x8",
          trellis_system: "VSP",
          soil_type: "Clay loam"
        }
      },
      headers: @headers
    )
    assert_response :success
    merlot_block = response.parsed_body
    merlot_block_id = merlot_block["id"]

    # MARK: Step 5 - Create vessels
    #
    # Two fermentation tanks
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
          can_store: true,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    tank_1 = response.parsed_body
    tank_1_id = tank_1["id"]

    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Tank F2",
          vessel_type: "fermentation_tank",
          capacity_liters: 1000,
          location: "Fermentation Room",
          can_ferment: true,
          can_age: false,
          can_blend: false,
          can_store: true,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    tank_2 = response.parsed_body
    tank_2_id = tank_2["id"]

    # Storage tanks for post-fermentation
    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Tank S1",
          vessel_type: "fermentation_tank",
          capacity_liters: 2000,
          location: "Storage Room",
          can_ferment: false,
          can_age: false,
          can_blend: true,
          can_store: true,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    storage_tank_1 = response.parsed_body
    storage_tank_1_id = storage_tank_1["id"]

    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Tank S2",
          vessel_type: "fermentation_tank",
          capacity_liters: 2000,
          location: "Storage Room",
          can_ferment: false,
          can_age: false,
          can_blend: true,
          can_store: true,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    storage_tank_2 = response.parsed_body
    storage_tank_2_id = storage_tank_2["id"]

    # Storage tank for blending
    make_request(
      :post,
      team_vessels_url(team_id),
      params: {
        vessel: {
          name: "Tank S3",
          vessel_type: "fermentation_tank",
          capacity_liters: 2000,
          location: "Storage Room",
          can_ferment: false,
          can_age: false,
          can_blend: true,
          can_store: true,
          properties: {
            tank_type: "Stainless Steel"
          }
        }
      },
      headers: @headers
    )
    assert_response :success
    blend_tank = response.parsed_body
    blend_tank_id = blend_tank["id"]

    # Several oak barrels for aging
    barrel_ids = []
    3.times do |i|
      make_request(
        :post,
        team_vessels_url(team_id),
        params: {
          vessel: {
            name: "Barrel #{i + 1}",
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
      barrel_ids << barrel["id"]
    end

    # MARK: Step 6 - Create intake events
    #
    # Cab intake
    make_request(
      :post,
      team_intake_events_url(team_id),
      params: {
        intake_event: {
          vineyard_block_id: cab_block_id,
          vintage_year: Time.current.year,
          quantity_kg: 1000,
          quantity_liters: 750,
          name: "2024 Cabernet",
          vessel_ids: [ tank_1_id ]
        }
      },
      headers: @headers
    )
    assert_response :success
    cab_intake = response.parsed_body
    cab_batch_id = cab_intake["wine_batch"]["id"]

    # Merlot intake
    make_request(
      :post,
      team_intake_events_url(team_id),
      params: {
        intake_event: {
          vineyard_block_id: merlot_block_id,
          vintage_year: Time.current.year,
          quantity_kg: 800,
          quantity_liters: 600,
          name: "2024 Merlot",
          vessel_ids: [ tank_2_id ]
        }
      },
      headers: @headers
    )
    assert_response :success
    merlot_intake = response.parsed_body
    merlot_batch_id = merlot_intake["wine_batch"]["id"]

    # Move both batches to post-fermentation in storage tank
    make_request(
      :post,
      team_transfer_events_url(team_id),
      params: {
        transfer_event: {
          wine_batch_id: cab_batch_id,
          destination_vessel_ids: [ storage_tank_1_id ],
          new_wine_batch_state: "post_fermentation",
          input_liters: 750,
          output_liters: 745,
          notes: "End fermentation"
        }
      },
      headers: @headers
    )
    assert_response :success

    make_request(
      :post,
      team_transfer_events_url(team_id),
      params: {
        transfer_event: {
          wine_batch_id: merlot_batch_id,
          destination_vessel_ids: [ storage_tank_2_id ],
          new_wine_batch_state: "post_fermentation",
          input_liters: 600,
          output_liters: 595,
          notes: "End fermentation"
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Step 7 - Create blending event
    make_request(
      :post,
      team_blending_events_url(team_id),
      params: {
        blending_event: {
          source_batch_ids: [ cab_batch_id, merlot_batch_id ],
          source_volumes: [ 745, 595 ],
          destination_vessel_ids: [ blend_tank_id ],
          name: "2024 Bordeaux Blend"
        }
      },
      headers: @headers
    )
    assert_response :success
    blend = response.parsed_body
    blend_batch_id = blend["wine_batch"]["id"]

    # MARK: Step 8 - Assign wine profile to blended batch
    make_request(
      :patch,
      team_wine_batch_url(team_id, blend_batch_id),
      params: {
        wine_batch: {
          wine_profile_id: wine_profile_id
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Step 9 – Transfer to barrels for aging
    make_request(
      :post,
      team_transfer_events_url(team_id),
      params: {
        transfer_event: {
          wine_batch_id: blend_batch_id,
          destination_vessel_ids: barrel_ids,
          new_wine_batch_state: "aging",
          input_liters: 1340,  # 745 + 595
          output_liters: 1335,
          notes: "Move to barrels for aging"
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Step 10 - Transfer back to storage for bottling
    make_request(
      :post,
      team_transfer_events_url(team_id),
      params: {
        transfer_event: {
          wine_batch_id: blend_batch_id,
          destination_vessel_ids: [ blend_tank_id ],
          new_wine_batch_state: "post_fermentation",
          input_liters: 1335,
          output_liters: 1330,
          notes: "Move to storage for bottling"
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Step 11 - Create bottling event
    make_request(
      :post,
      team_bottling_events_url(team_id),
      params: {
        bottling_event: {
          wine_batch_id: blend_batch_id,
          wine_profile_id: wine_profile_id,
          bottle_capacity_ml: 750,
          bottle_count: 1773,  # 1330L / 0.75L = 1773.33 bottles
          name: "2024 Bordeaux Blend - Spring Bottling"
        }
      },
      headers: @headers
    )
    assert_response :success

    # MARK: Final verifications
    make_request(
      :get,
      team_wine_batch_url(team_id, blend_batch_id),
      headers: @headers
    )
    assert_response :success
    final_batch = response.parsed_body
    assert_equal "bottled", final_batch["state"]
    assert_equal wine_profile_id, final_batch["wine_profile"]["id"]
  end

  def make_request(method, path, **opts)
    send(method, path, **opts)
  end
end
