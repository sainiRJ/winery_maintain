#!/usr/bin/env ruby

puts "=== TEAM PROFILE INTEGRATION FLOW TEST ==="
puts "Testing the actual application flow: Controller -> Service -> Assistant"
puts ""

# Get test data from actual database
team = Team.find_by(name: 'InfolyzeTest')
if team.nil?
  puts "❌ InfolyzeTest team not found"
  exit
end

user = User.first
wine_batches = team.wine_batches.limit(3)
vineyard_blocks = team.vineyard_blocks.limit(3)

puts "Test Data:"
puts "- Team: #{team.name} (ID: #{team.id})"
puts "- User: #{user.name} (ID: #{user.id})"
puts "- Wine Batches: #{wine_batches.map(&:name).join(', ')}"
puts "- Vineyard Blocks: #{vineyard_blocks.map(&:name).join(', ')}"
puts ""

# Create integration test log file
integration_log_file = Rails.root.join('team_profile_integration_flow_log.txt')
File.open(integration_log_file, 'w') do |f|
  f.puts "=== TEAM PROFILE INTEGRATION FLOW TEST LOG ==="
  f.puts "Timestamp: #{Time.current}"
  f.puts "Team: #{team.name} (ID: #{team.id})"
  f.puts "User: #{user.name} (ID: #{user.id})"
  f.puts "Wine Batches: #{wine_batches.map(&:name).join(', ')}"
  f.puts "Vineyard Blocks: #{vineyard_blocks.map(&:name).join(', ')}"
  f.puts "Model: claude-haiku-4-5"
  f.puts ""
end

# Test scenarios using actual database data
test_scenarios = [
  {
    name: "Basic Info Update",
    message: "Our winery name is now 'Napa Valley Estates'",
    expected_section: "basic_info",
    expected_field: "team_name",
    wine_batch: wine_batches[0]
  },
  {
    name: "Production Data",
    message: "We produce 15,000 cases annually",
    expected_section: "production_details",
    expected_field: "annual_production",
    wine_batch: wine_batches[1]
  },
  {
    name: "Equipment Addition",
    message: "We just bought a new destemmer",
    expected_section: "processing_equipment",
    expected_field: "equipment",
    wine_batch: wine_batches[2]
  },
  {
    name: "Vineyard Block Update",
    message: "We planted 5 acres of #{vineyard_blocks[0].name}",
    expected_section: "location_terroir",
    expected_field: "vineyard_varieties",
    wine_batch: wine_batches[0]
  },
  {
    name: "Wine Batch Production",
    message: "Our #{wine_batches[1].name} wine batch is producing 2,000 cases",
    expected_section: "production_details",
    expected_field: "wine_batch_production",
    wine_batch: wine_batches[1]
  }
]

puts "=" * 80
puts "🧪 INTEGRATION FLOW TEST"
puts "=" * 80

results = { success: 0, total: 0 }

test_scenarios.each_with_index do |test, index|
  puts "\n--- Integration Test #{index + 1}: #{test[:name]} ---"
  puts "Message: #{test[:message]}"
  puts "Expected: #{test[:expected_section]}.#{test[:expected_field]}"
  puts "Wine Batch: #{test[:wine_batch].name} (ID: #{test[:wine_batch].id})"
  
  # Log to file
  File.open(integration_log_file, 'a') do |f|
    f.puts "\n" + "=" * 80
    f.puts "INTEGRATION TEST #{index + 1}: #{test[:name]}"
    f.puts "=" * 80
    f.puts "Message: #{test[:message]}"
    f.puts "Expected Section: #{test[:expected_section]}"
    f.puts "Expected Field: #{test[:expected_field]}"
    f.puts "Wine Batch: #{test[:wine_batch].name} (ID: #{test[:wine_batch].id})"
    f.puts ""
  end
  
  begin
    # Step 1: Create a chat through the actual controller flow
    puts "  Step 1: Creating chat through TeamProfileAssistantController..."
    
    # Simulate the controller action with actual data
    chat_params = {
      title: "Integration Test #{index + 1} - #{test[:name]}",
      team_id: team.id,
      wine_batch_id: test[:wine_batch].id
    }
    
    # Create chat using the actual controller logic
    chat = user.chats.create!(
      title: chat_params[:title],
      system_prompt: File.read(Rails.root.join('config/prompts/team_profile_assistant_sys_prompt.txt')),
      team: team,
      wine_batch: test[:wine_batch]
    )
    
    puts "    ✅ Chat created: #{chat.title} (ID: #{chat.id})"
    
    # Log the system prompt
    File.open(integration_log_file, 'a') do |f|
      f.puts "SYSTEM PROMPT:"
      f.puts chat.system_prompt
      f.puts ""
    end
    
    # Step 2: Send message through the actual service
    puts "  Step 2: Sending message through AnthropicLlmService..."
    
    # Create user message
    user_msg = chat.messages.create!(
      type: 'ChatMessages::UserMessage',
      content: test[:message]
    )
    
    puts "    ✅ User message created: #{user_msg.content[0..50]}..."
    
    # Log the user message
    File.open(integration_log_file, 'a') do |f|
      f.puts "USER MESSAGE:"
      f.puts test[:message]
      f.puts ""
    end
    
    # Step 3: Process through the actual LLM service (Step 1 - Initial message)
    puts "  Step 3: Processing initial message through AnthropicLlmService..."
    
    llm_service = AnthropicLlmService.new(api_key_type: :chat)
    
    assistant_text1 = ""
    confirmation_requested = false
    
    # Process the initial message
    llm_service.send_message(
      system: chat.system_prompt,
      history: [user_msg],
      allowed_tools: Assistant::ToolsTeamProfile::ALL
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        assistant_text1 += text_delta
      elsif text_block.present?
        assistant_text1 += text_block
      end
      
      if done
        if assistant_text1.downcase.include?('confirm') || assistant_text1.downcase.include?('should i') || assistant_text1.downcase.include?('update your team profile')
          confirmation_requested = true
          puts "    ✅ Confirmation requested"
        else
          puts "    ❌ No confirmation requested"
        end
      end
    end
    
    # Log the first LLM response
    File.open(integration_log_file, 'a') do |f|
      f.puts "LLM RESPONSE 1:"
      f.puts "Confirmation Requested: #{confirmation_requested}"
      f.puts "Response Text:"
      f.puts assistant_text1
      f.puts ""
    end
    
    # Step 4: Send confirmation response (Step 2 - User confirmation)
    puts "  Step 4: Sending user confirmation..."
    
    user_confirmation = "Yes, please update my team profile with this information."
    user_msg2 = chat.messages.create!(
      type: 'ChatMessages::UserMessage',
      content: user_confirmation
    )
    
    # Log the user confirmation
    File.open(integration_log_file, 'a') do |f|
      f.puts "USER CONFIRMATION:"
      f.puts user_confirmation
      f.puts ""
    end
    
    # Step 5: Process confirmation and execute tool
    puts "  Step 5: Processing confirmation and executing tool..."
    
    assistant_text2 = ""
    tool_called = false
    tool_name = nil
    tool_arguments = nil
    api_response = nil
    
    # Process the confirmation message
    llm_service.send_message(
      system: chat.system_prompt,
      history: [user_msg, user_msg2],
      allowed_tools: Assistant::ToolsTeamProfile::ALL
    ) do |text_delta, text_block, tool_call, done|
      if text_delta.present?
        assistant_text2 += text_delta
      elsif text_block.present?
        assistant_text2 += text_block
      end
      
      if tool_call.present?
        tool_called = true
        tool_name = tool_call.name
        tool_arguments = tool_call.arguments rescue "N/A"
        puts "    🔧 Tool called: #{tool_name}"
        puts "    📋 Arguments: #{tool_arguments}"
      end
      
      if done
        # Capture the API response for logging
        api_response = llm_service.instance_variable_get(:@last_response)
        
        if tool_called
          puts "    ✅ Tool called by LLM successfully"
          results[:success] += 1
        else
          puts "    ❌ No tool called by LLM - hallucination"
        end
        results[:total] += 1
      end
    end
    
    # Log the final LLM response and API details
    File.open(integration_log_file, 'a') do |f|
      f.puts "LLM RESPONSE 2:"
      f.puts "Tool Called: #{tool_called}"
      f.puts "Tool Name: #{tool_name}"
      f.puts "Tool Arguments: #{tool_arguments}"
      f.puts "Response Text:"
      f.puts assistant_text2
      f.puts ""
      
      if api_response.present?
        f.puts "API RESPONSE DETAILS:"
        f.puts "Model: #{api_response['model']}"
        f.puts "Usage: #{api_response['usage']}"
        f.puts "Stop Reason: #{api_response['stop_reason']}"
        f.puts ""
      end
      
      f.puts "RESULT: #{tool_called ? 'SUCCESS' : 'FAILURE'}"
      f.puts ""
    end
    
    # Step 6: Actually execute the tools if they were called
    if tool_called
      puts "  Step 6: Actually executing tools..."
      
      # Create a mock tool call object for the service
      require 'ostruct'
      mock_tool_call = OpenStruct.new(
        name: tool_name,
        arguments: tool_arguments.is_a?(String) ? JSON.parse(tool_arguments) : tool_arguments
      )
      
      # Actually execute the tools using the same logic as the controller
      begin
        case tool_name
        when 'update_team_profile_field'
          puts "    🔧 Executing update_team_profile_field tool..."
          result = TeamProfileService.update_field(
            team,
            mock_tool_call.arguments["section_key"],
            mock_tool_call.arguments["field_name"],
            mock_tool_call.arguments["value"]
          )
          if result[:success]
            puts "    ✅ Tool executed successfully: #{result[:message]}"
          else
            puts "    ❌ Tool execution failed: #{result[:error]}"
          end
        when 'update_team_profile_section'
          puts "    🔧 Executing update_team_profile_section tool..."
          result = TeamProfileService.update_section(
            team,
            mock_tool_call.arguments["section_key"],
            mock_tool_call.arguments["field_updates"]
          )
          if result[:success]
            puts "    ✅ Tool executed successfully: #{result[:message]}"
          else
            puts "    ❌ Tool execution failed: #{result[:error]}"
          end
        when 'add_to_team_profile_array'
          puts "    🔧 Executing add_to_team_profile_array tool..."
          result = TeamProfileService.add_to_array_field(
            team,
            mock_tool_call.arguments["section_key"],
            mock_tool_call.arguments["field_name"],
            mock_tool_call.arguments["value"]
          )
          if result[:success]
            puts "    ✅ Tool executed successfully: #{result[:message]}"
          else
            puts "    ❌ Tool execution failed: #{result[:error]}"
          end
        when 'remove_from_team_profile_array'
          puts "    🔧 Executing remove_from_team_profile_array tool..."
          result = TeamProfileService.remove_from_array_field(
            team,
            mock_tool_call.arguments["section_key"],
            mock_tool_call.arguments["field_name"],
            mock_tool_call.arguments["value"]
          )
          if result[:success]
            puts "    ✅ Tool executed successfully: #{result[:message]}"
          else
            puts "    ❌ Tool execution failed: #{result[:error]}"
          end
        end
      rescue => e
        puts "    ❌ Tool execution error: #{e.message}"
      end
    end
    
    # Clean up
    chat.destroy
    puts "    🧹 Chat cleaned up"
    
  rescue => e
    puts "    ❌ Error in integration test: #{e.message}"
    File.open(integration_log_file, 'a') do |f|
      f.puts "ERROR: #{e.message}"
      f.puts "Backtrace: #{e.backtrace.first(5).join("\n")}"
    end
    results[:total] += 1
  end
end

puts "\n" + "=" * 80
puts "📊 INTEGRATION FLOW TEST RESULTS"
puts "=" * 80

success_rate = results[:total] > 0 ? (results[:success].to_f / results[:total] * 100).round(1) : 0
puts "Success: #{results[:success]}/#{results[:total]} (#{success_rate}%)"

# Log final results
File.open(integration_log_file, 'a') do |f|
  f.puts "\n" + "=" * 80
  f.puts "FINAL RESULTS"
  f.puts "=" * 80
  f.puts "Success: #{results[:success]}/#{results[:total]} (#{success_rate}%)"
  f.puts "Timestamp: #{Time.current}"
end

puts ""
puts "📄 Integration flow test log saved to: #{integration_log_file}"
puts "=" * 80
puts "🎯 INTEGRATION FLOW TEST COMPLETE"
puts "=" * 80
