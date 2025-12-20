# Generate Assessment Prompt Output
# This script connects to the database, retrieves assessment data, builds the LLM prompt, and outputs everything to a single file

require "json"

puts "=" * 80
puts "GENERATING ASSESSMENT PROMPT OUTPUT"
puts "=" * 80

# Find the cuvaide-test team
team = Team.find_by(name: "cuvaide-test")
if team.nil?
  puts "❌ cuvaide-test team not found."
  exit
end

puts "✅ Using team: #{team.name} (ID: #{team.id})"

# Get all wine batches with their data
wine_batches = team.wine_batches.includes(:measurements, :assessment_issues, :assessments)
puts "✅ Found #{wine_batches.count} wine batches"

# Create output file
output_file = "assessment_prompt_comprehensive_output_#{Time.current.strftime('%Y%m%d_%H%M%S')}.txt"
File.open(output_file, "w") do |file|
  file.puts "=" * 80
  file.puts "COMPREHENSIVE WINE BATCH ASSESSMENT PROMPT OUTPUT"
  file.puts "Generated: #{Time.current}"
  file.puts "Team: #{team.name} (ID: #{team.id})"
  file.puts "=" * 80
  file.puts

  # Database Overview
  file.puts "DATABASE OVERVIEW:"
  file.puts "-" * 40
  file.puts "Total Wine Batches: #{wine_batches.count}"
  file.puts "Total Measurements: #{Measurement.where(measurable: wine_batches).count}"
  file.puts "Total Issues: #{WineBatchIssue.where(wine_batch: wine_batches).count}"
  file.puts "Total Assessments: #{WineBatchAssessment.where(wine_batch: wine_batches).count}"
  file.puts

  wine_batches.each_with_index do |wine_batch, batch_index|
    file.puts "=" * 80
    file.puts "WINE BATCH #{batch_index + 1}: #{wine_batch.name}"
    file.puts "=" * 80
    file.puts

    # Wine Batch Details
    file.puts "WINE BATCH DETAILS:"
    file.puts "-" * 40
    file.puts "ID: #{wine_batch.id}"
    file.puts "Name: #{wine_batch.name}"
    file.puts "State: #{wine_batch.state}"
    file.puts "Created: #{wine_batch.created_at}"
    file.puts "Updated: #{wine_batch.updated_at}"
    file.puts

    # Measurements
    measurements = wine_batch.measurements.order(measured_at: :desc).limit(15)
    file.puts "RECENT MEASUREMENTS (#{measurements.count}):"
    file.puts "-" * 40
    measurements.each do |measurement|
      file.puts "Date: #{measurement.measured_at}"
      file.puts "User: #{measurement.user&.email || 'Unknown'}"
      file.puts "Measurements: #{measurement.measurements.inspect}"
      file.puts "Notes: #{measurement.notes}"
      file.puts
    end

    # Active Issues
    active_issues = wine_batch.assessment_issues.where(issue_status: "open")
    file.puts "ACTIVE ISSUES (#{active_issues.count}):"
    file.puts "-" * 40
    active_issues.each do |issue|
      file.puts "ID: #{issue.id}"
      file.puts "Description: #{issue.description}"
      file.puts "Severity: #{issue.severity}"
      file.puts "Created: #{issue.created_at}"
      file.puts "Created by Assessment: #{issue.created_by_assessment&.id || 'None'}"
      file.puts
    end

    # Resolved Issues
    resolved_issues = wine_batch.assessment_issues.where(issue_status: "resolved")
    file.puts "RESOLVED ISSUES (#{resolved_issues.count}):"
    file.puts "-" * 40
    resolved_issues.each do |issue|
      file.puts "ID: #{issue.id}"
      file.puts "Description: #{issue.description}"
      file.puts "Severity: #{issue.severity}"
      file.puts "Created: #{issue.created_at}"
      file.puts "Resolved: #{issue.resolved_at}"
      file.puts "Resolution Reason: #{issue.resolution_reason}"
      file.puts "Resolution Evidence: #{issue.resolution_evidence}"
      file.puts
    end

    # Assessments
    assessments = wine_batch.assessments.order(assessed_at: :desc).limit(10)
    file.puts "RECENT ASSESSMENTS (#{assessments.count}):"
    file.puts "-" * 40
    assessments.each do |assessment|
      file.puts "ID: #{assessment.id}"
      file.puts "Status: #{assessment.status}"
      file.puts "Assessed At: #{assessment.assessed_at}"
      file.puts "User: #{assessment.user&.email || 'Unknown'}"
      file.puts "Content: #{assessment.content}"
      file.puts
    end

    # Work Orders
    work_orders = WorkOrder.where(workable: wine_batch).order(created_at: :desc).limit(10)
    file.puts "RECENT WORK ORDERS (#{work_orders.count}):"
    file.puts "-" * 40
    work_orders.each do |work_order|
      file.puts "ID: #{work_order.id}"
      file.puts "Title: #{work_order.title}"
      file.puts "Type: #{work_order.type}"
      file.puts "Status: #{work_order.status}"
      file.puts "Created: #{work_order.created_at}"
      file.puts "Completed: #{work_order.completion_date}"
      file.puts "Description: #{work_order.description}"
      file.puts
    end

    file.puts "=" * 80
    file.puts "LLM ASSESSMENT PROMPT GENERATION"
    file.puts "=" * 80

    # Generate the assessment report
    report = WineBatchReportService.generate(wine_batch)
    file.puts "WINE BATCH REPORT:"
    file.puts "-" * 40
    file.puts report
    file.puts

    # Get the assessment service and build the prompt
    assessment_service = WineBatchAssessmentService.new
    prompt = assessment_service.send(:build_prompt, wine_batch, report)

    file.puts "FULL LLM PROMPT:"
    file.puts "-" * 40
    file.puts prompt
    file.puts

    file.puts "=" * 80
    file.puts "PROMPT ANALYSIS"
    file.puts "=" * 80
    file.puts "Prompt Length: #{prompt.length} characters"
    file.puts "Active Issues in Context: #{active_issues.count}"
    file.puts "Resolved Issues in Context: #{resolved_issues.count}"
    file.puts "Recent Measurements: #{measurements.count}"
    file.puts "Recent Assessments: #{assessments.count}"
    file.puts "Recent Work Orders: #{work_orders.count}"
    file.puts

    file.puts "=" * 80
    file.puts "END OF WINE BATCH #{batch_index + 1}"
    file.puts "=" * 80
    file.puts
    file.puts
  end

  # Summary
  file.puts "=" * 80
  file.puts "SUMMARY"
  file.puts "=" * 80
  file.puts "Total Wine Batches Processed: #{wine_batches.count}"
  file.puts "Total Measurements: #{Measurement.where(measurable: wine_batches).count}"
  file.puts "Total Active Issues: #{WineBatchIssue.where(wine_batch: wine_batches, issue_status: 'open').count}"
  file.puts "Total Resolved Issues: #{WineBatchIssue.where(wine_batch: wine_batches, issue_status: 'resolved').count}"
  file.puts "Total Assessments: #{WineBatchAssessment.where(wine_batch: wine_batches).count}"
  file.puts "Total Work Orders: #{WorkOrder.where(workable: wine_batches).count}"
  file.puts
  file.puts "Output File: #{output_file}"
  file.puts "Generated: #{Time.current}"
  file.puts "=" * 80
end

puts "✅ Comprehensive assessment prompt output generated!"
puts "📄 Output saved to: #{output_file}"
puts "📊 File contains:"
puts "   - Database overview"
puts "   - All wine batch details"
puts "   - Recent measurements for each batch"
puts "   - Active and resolved issues"
puts "   - Recent assessments"
puts "   - Recent work orders"
puts "   - Wine batch reports"
puts "   - Full LLM prompts for each batch"
puts "   - Prompt analysis and statistics"
puts "   - Summary of all data"
