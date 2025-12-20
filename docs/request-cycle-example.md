# Dev onboarding: understanding the request lifecycle

This document serves as an example of how a request flows through the system, and is meant to be used as a reference for understanding how to build new features.

It uses the example of creating a wine batch via an intake event, but is fairly representative of how all complex operations work.

## 1. HTTP Request

The client sends a POST request to create an intake event:

```
POST /teams/123/intake_events
Authorization: Bearer eyJhbGc...
Content-Type: application/json

{
  "intake_event": {
    "vineyard_block_id": 456,
    "vintage_year": 2024,
    "quantity_kg": 1000,
    "quantity_liters": 750,
    "name": "2024 Cabernet Franc",
    "vessel_ids": [789, 790]
  }
}
```

## 2. Authentication & Authorization

The `IntakeEventsController` (mapped via `routes.rb`) processes the request:

- `JwtAuthentication` concern extracts and verifies the JWT token
- `current_user` is populated from the token payload
- Controller's `authorize_team_admin` ensures the user has sufficient privileges

## 3. Parameter Validation

The controller extracts and validates parameters:

- Required parameters are validated with strong parameters
- Numeric values are coerced to the correct type
- References to vineyard blocks and vessels are resolved to actual objects
- API-level validations occur before business logic begins

## 4. Service Invocation

The controller instantiates and calls the intake service:

```ruby
service = IntakeService.new
input = IntakeService::Input.new(
  user: current_user,
  vineyard_block: vineyard_block,
  vessels: vessels,
  # ... additional parameters
)
result = service.create_intake(input)
```

## 5. Business Logic & Validation

The `IntakeService` handles all business logic:

- Validates the vineyard block belongs to the team
- Ensures vessels are available and have appropriate capabilities
- Confirms quantities are positive numbers
- Enforces additional business rules

## 6. Database Transaction

The service uses a transaction to ensure data integrity:

- Creates a new `WineBatch` record in the "pre_fermentation" state
- Creates an `IntakeEvent` record linking vineyard block to wine batch
- Creates `IntakeEventVessel` join records for tracking vessel usage
- Sets `current_wine_batch` on vessels to show they're occupied
- If any step fails, the entire transaction is rolled back

## 7. Post-Creation Triggers

After successful creation:

- `TriggersWineBatchAssessment` concern queues an assessment job
- `AssessWineBatchJob` runs asynchronously to evaluate the new batch
- If a work order was referenced, it's marked as completed

## 8. Response Formatting

The controller uses Jbuilder views to format the response:

- `render :show, status: :created` renders the intake_events/show view
- Jbuilder templates format the output with associated relations
- The result includes the new wine batch and its relationships

## 9. HTTP Response

The client receives a 201 Created response with the new resource:

```
HTTP/1.1 201 Created
Content-Type: application/json

{
  "id": 123,
  "vintage_year": 2024,
  "quantity_kg": 1000,
  "quantity_liters": 750,
  "intake_at": "2024-03-04T14:32:10Z",
  "wine_batch": {
    "id": 456,
    "name": "2024 Cabernet Franc",
    "state": "pre_fermentation",
    "current_volume_liters": 750
    // ...
  },
  "vineyard_block": {
    "id": 456,
    "name": "Block A",
    // ...
  }
  // ...
}
```
