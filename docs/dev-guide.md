# CuvAide Development Guide

## Architecture Overview

CuvAide implements a domain-driven design where the winemaking process is modeled through immutable events and stateful entities. The architecture follows a layered approach with clear separation of concerns:

## Core Architecture Patterns

### Event-Driven State Management

The application captures the winemaking process through a series of immutable events that form an audit trail:

1. Events like `IntakeEvent`, `TransferEvent`, and `BlendingEvent` represent discrete actions in the winemaking process
2. Each event modifies the state of one or more entities (primarily `WineBatch` and `Vessel`)
3. Events are never modified after creation, ensuring a reliable history

For example, when wine moves between vessels:

```
TransferEvent → Updates WineBatch state → Reassigns Vessels → Triggers assessment
```

### Service-Oriented Operations

Complex operations are encapsulated in service objects that:

1. Validate input parameters and business rules
2. Execute multi-entity transactions
3. Ensure data integrity via database transactions
4. Return structured result objects

Services like `BlendingService` handle complex operations that affect multiple entities, ensuring all changes succeed or fail together. These services prevent controllers from containing business logic and enable reuse across different entry points.

### Team-Based Multi-Tenancy

All domain objects belong to a `Team`, implementing a multi-tenant architecture:

1. Controllers verify team membership before allowing access
2. Domain validations ensure cross-entity references stay within team boundaries
3. Models validate team associations to prevent data leakage between tenants

## Authentication and Authorization

The system implements a JWT-based authentication flow:

1. Initial OAuth authentication via `AuthService` creates/updates `User` and `Identity` records
2. `JwtService` issues signed tokens with expiration
3. `JwtAuthentication` concern in controllers validates tokens and loads current user
4. Role-based authorization checks (`admin_of?`, `member_of?`) gate specific actions

This pattern allows for stateless authentication while maintaining granular permissions.

## API Design Patterns

Controllers follow consistent patterns through shared concerns:

1. `ErrorHandling` standardizes how validation and application errors are presented
2. `PaginationSupport` implements RFC 5988 Link headers with metadata
3. `SortSupport` provides flexible attribute-based sorting
4. All controllers inherit these behaviors via `ApplicationController`

Resources are always scoped to teams, with uniform URL structures:

```
/teams/:team_id/resource_type[/:resource_id][/nested_resources]
```

## AI Integration Architecture

The AI assistant system uses a streaming response pattern:

1. `WineBatchAssistantController` manages conversation state
2. `AnthropicLlmService` handles communication with Claude LLM
3. Server-sent events (SSE) deliver real-time streaming responses
4. Tool use system allows AI to initiate actions (create work orders)

The AI system is isolated from direct database interactions, only affecting the system through tool calls that follow the same validation paths as user actions.

## Event-Based Triggers

The system uses callbacks to maintain consistency:

1. `TriggersWineBatchAssessment` concern watches for significant events
2. `AssessWineBatchJob` performs asynchronous assessment via LLM
3. `WineBatch` maintains assessment state for monitoring

This pattern ensures wine batches are automatically assessed when key events occur, without requiring explicit assessment requests.

## Data Flow Pattern

Typical data flow through the system follows a consistent pattern:

1. Client request → JWT validation → Controller
2. Controller → Parameter validation → Service object
3. Service → Business rule validation → Database transaction
4. Transaction → State changes → Event creation
5. Event triggers → Background jobs → LLM assessments
6. Response formatting → JSON views → Client

This layered approach provides clear boundaries of responsibility and enables effective testing and maintenance.

> [!NOTE]
> For an example, check out [request-cycle-example.md](./request-cycle-example.md)

## Adding features

### New types of work orders

Work orders in CuvAide use single-table inheritance to handle different task types for winemaking operations. This guide explains how to add a new work order type to the system.

#### 1. Create the Work Order Model

Create a new class that inherits from the appropriate base class in `app/models/work_orders/`:

```ruby
# app/models/work_orders/racking_work_order.rb
class WorkOrders::RackingWorkOrder < WorkOrders::WineBatchWorkOrder
  # Type-specific validations and behavior
  validates :details, presence: true

  # Custom methods for your work order type
  def racking_method
    details["racking_method"]
  end
end
```

Choose the appropriate parent class:

- `WineBatchWorkOrder` for operations on wine batches
- `VineyardBlockWorkOrder` for vineyard operations
- `VesselMaintenanceWorkOrder` for vessel-related tasks
- `GenericWorkOrder` for tasks not tied to a specific resource

#### 2. Register the Work Order Type

Add your new type to the mapping in `app/models/work_order.rb`:

```ruby
# In WorkOrder::TYPES hash
TYPES = {
  # Existing types...
  "racking" => WorkOrders::RackingWorkOrder.name,
}.freeze
```

This maps the string identifier to the class name for routing and instantiation.

#### 3. Add Type-Specific Parameters

Update `WorkOrdersController#work_order_params` to handle any type-specific parameters:

```ruby
def work_order_params
  params.require(:work_order).permit(
    # Existing parameters...
  ).tap do |whitelisted|
    # Add handling for new parameters
    if whitelisted[:type] == "racking"
      racking_params = params.dig(:work_order, :racking_details)
      whitelisted[:details] = {
        racking_method: racking_params[:method],
        # Other racking-specific details
      } if racking_params.present?
    end
  end
end
```

#### 4. Controller Customization

If needed, modify the `build_work_order` method in the `WorkOrdersController` to handle your new type:

```ruby
def build_work_order
  # Existing case statement
  case type_class
  # ...
  when WorkOrders::RackingWorkOrder.name
    wine_batch = @team.wine_batches.find(work_order_params[:wine_batch_id])
    @team.work_orders.build(
      work_order_params.merge(
        type: type_class,
        workable: wine_batch,
      )
    )
  # ...
  end
end
```

#### 5. UI Considerations (for Frontend Developers)

Provide the frontend with information about the new work order type:

- Add details to API documentation
- Specify required parameters
- Document any special handling needed

#### 6. Add Required Business Logic

If your work order has completion requirements or special logic:

```ruby
# In your WorkOrders::RackingWorkOrder class
def validate_completion(params)
  # Implement validation logic for what constitutes completion
  return false unless params[:racking_details].present?
  # More validations...
  true
end
```

#### 7. Update Work Order Handling in Services

If this work order type integrates with operations in services (like `TransferService`), update those services to recognize and handle the new type.

#### 8. Testing

Create tests for your new work order type:

1. **Model Tests**: Verify validations, methods, and behavior
2. **Controller Tests**: Test creation, listing, filtering, and completion
3. **Integration Tests**: Test the work order in real workflows
4. **Service Integration**: If applicable, test integration with services

Add tests in:

- `test/models/work_orders/racking_work_order_test.rb`
- `test/controllers/work_orders_controller_test.rb` (additional cases)
- `test/integration/racking_flow_test.rb` (if creating a new workflow)

#### 9. Documentation

Update documentation to include:

- Purpose of the new work order type
- Required fields and parameters
- Completion requirements
- Examples of typical usage

This ensures consistent implementation and helps future developers understand your addition to the system.

> [!NOTE]
> Adding a work order to the system doesn't automatically add it to the AI assistant; that requires adding a tool to the assistant. See the next section for more information.

### Supporting new tools in the wine batch assistant conversations

The Wine Batch Assistant allows an AI to perform actions through tools. This guide explains how to add a new tool to the system.

#### 1. Define the Tool in the Tools Module

Add your new tool definition in `app/models/assistant/tools.rb`:

```ruby
# Define the tool name constant
ANALYZE_WINE_TOOL_NAME = "analyze_wine_batch"

# Define parameter schema for the tool
ANALYZE_PARAMETERS = {
  type: "object",
  properties: {
    wine_batch_id: Parameters::WINE_BATCH_ID,
    analysis_type: {
      type: "string",
      enum: ["risk_assessment", "quality_forecast", "aging_potential"],
      description: "Type of analysis to perform"
    }
  },
  required: [:wine_batch_id, :analysis_type]
}

# Create the tool object
ANALYZE_WINE_TOOL = Assistant::Tool.new(
  name: ANALYZE_WINE_TOOL_NAME,
  description: "Performs detailed analysis on a wine batch",
  parameters: ANALYZE_PARAMETERS
)

# Add to the appropriate tool array
WORK_ORDERS = [
  # Existing tools...
  ANALYZE_WINE_TOOL
]
```

Ensure you:

- Create a constant for the tool name
- Define the parameters schema
- Create a Tool object
- Add it to the appropriate tool array

#### 2. Implement Tool Execution Logic

Add a method to execute your tool in `app/controllers/wine_batch_assistant_controller.rb`:

```ruby
# In the run_tool method, add your tool to the case statement
def run_tool(tool_call)
  case tool_call.name
  # Existing tools...
  when Assistant::Tools::ANALYZE_WINE_TOOL_NAME
    analyze_wine_batch(tool_call)
  else
    Assistant::ToolCallResult.error(
      tool_call,
      "Unsupported tool: #{tool_call.name}"
    )
  end
end

# Add a private method to handle your tool
private

def analyze_wine_batch(tool_call)
  args = tool_call.arguments
  validate_required_args!(
    args,
    ["wine_batch_id", "analysis_type"]
  )

  wine_batch = @team.wine_batches.find_by(id: args["wine_batch_id"])
  unless wine_batch
    return Assistant::ToolCallResult.error(
      tool_call,
      "Wine batch with ID #{args['wine_batch_id']} not found"
    )
  end

  # Perform the analysis - call a service, generate a report, etc.
  analysis_result = perform_analysis(wine_batch, args["analysis_type"])

  # Return the result
  Assistant::ToolCallResult.success(tool_call, analysis_result)
end

def perform_analysis(wine_batch, analysis_type)
  # Implement your analysis logic
  # Return a hash with the analysis results
  {
    summary: "Analysis summary for #{wine_batch.name}",
    details: "Detailed analysis would go here",
    recommendations: ["Recommendation 1", "Recommendation 2"]
  }
end
```

#### 3. Add Human-Friendly Display Support

Update the `human_friendly_tool_call` method in `app/models/assistant/tools.rb` to support your new tool:

```ruby
def self.human_friendly_tool_call(tool_call)
  data = case tool_call.name
  # Existing cases...
  when ANALYZE_WINE_TOOL_NAME
    {
      name: "Wine Batch Analysis",
      description: "Analysis type: #{tool_call.arguments['analysis_type']}"
    }
  else
    # Default case...
  end

  data
end
```

#### 4. Add Any Required Services or Models

If your tool needs to perform complex operations:

1. Consider creating a dedicated service class:

   ```ruby
   # app/services/wine_batch_analysis_service.rb
   class WineBatchAnalysisService
     def perform(wine_batch, analysis_type)
       # Analysis implementation
     end
   end
   ```

2. Inject it into the controller or initialize it as needed.

#### 5. Update System Prompt (If Needed)

If the AI needs to know how to use your new tool, consider updating the system prompt in `config/prompts/wine_batch_assistant_sys_prompt.txt`.

#### 6. Testing

Add tests for your new tool:

1. **Unit Tests**: Verify the tool execution logic works correctly
2. **Integration Tests**: Test the AI's interaction with the tool
3. **Controller Tests**: Test the endpoint with direct tool calls

Add these tests in:

- `test/controllers/wine_batch_assistant_controller_test.rb`
- `test/models/assistant/tools_test.rb` (if it exists)

#### 7. Documentation

Update documentation to cover:

- What the tool does
- Required parameters
- Sample inputs and outputs
- Common use cases

By following these steps, you'll add a new tool that the AI assistant can use within wine batch conversations.

### Supporting new measurements

Measurements in CuvAide track wine parameters like pH, alcohol content, and acidity. This guide explains how to add a new measurement type to the system.

#### 1. Define the Measurement Type

Add your new measurement type to the `MeasurementType::ALL` array in `app/models/measurement_type.rb`:

```ruby
MeasurementType::ALL = [
  # Existing measurement types...

  MeasurementType.new(
    id: "volatile_acidity",
    type: :decimal,
    range: 0.1..1.5,
    unit: "g/L",
    description: "Volatile Acidity"
  ),
]
```

Important attributes:

- `id`: Unique identifier used in API requests and storage
- `type`: Data type (currently supports `:decimal`)
- `range`: Valid range of values for validation
- `unit`: Unit of measurement for display
- `description`: Human-readable name

The system automatically builds a hash map (`MeasurementType::SUPPORTED`) from this array.

#### 2. Update Controller Logic (if needed)

The `MeasurementsController` already validates against the `MeasurementType::SUPPORTED` hash, so it should automatically support your new type once added to the array.

If your measurement type requires special handling beyond standard validation:

```ruby
# In app/controllers/measurements_controller.rb
def create
  # Add any special handling for your new measurement type
  if params[:measurement][:measurements].key?("volatile_acidity")
    # Special preprocessing if needed
  end

  # Existing code continues...
end
```

#### 3. Update Work Order Support

Measurement work orders can require specific measurements. The system already validates against supported types, so your new type will be available in work orders automatically.

If you need to add special handling for your measurement type in work orders:

```ruby
# In app/models/work_orders/measurement_work_order.rb
def special_validation_for_volatile_acidity(measurement)
  # Special validation logic
  return false unless measurement.measurements["volatile_acidity"].present?
  # Further validation...
  true
end
```

#### 4. Add API Documentation

Update any API documentation to include the new measurement type:

- Add it to the supported measurements list
- Document its range, unit, and description
- Note any special requirements or behaviors

#### 5. Testing

Add tests for your new measurement type:

1. **Validation Tests**: Verify the system properly validates the new measurement type
2. **Work Order Tests**: Test that work orders can require the new measurement type
3. **API Tests**: Test creating measurements with the new type
4. **Integration Tests**: Test the measurement in real workflows

Relevant test files:

- `test/models/measurement_test.rb`
- `test/models/work_orders/measurement_work_order_test.rb`
- `test/controllers/measurements_controller_test.rb`

#### 6. Frontend Considerations

For frontend developers:

- New measurement type will be available through the `/measurements/supported` endpoint
- Update any measurement type dropdowns or selection interfaces
- Add appropriate input validation matching the defined range
- Consider adding specific input controls if needed

By following these steps, you'll add a new measurement type that's consistently supported throughout the system, from data entry to validation to reporting.
