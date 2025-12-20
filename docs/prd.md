# CuvAide Winemaking Platform PRD

CuvAide API is a comprehensive winemaking management platform designed to track and manage the entire winemaking process from harvest to bottling. The platform enables wineries to maintain detailed records of their vineyard blocks, fermentation processes, and wine batches while managing work orders and tracking wine profiles.

The API provides the core primitives and record keeping functionality that powers all winemaking data management, from basic CRUD operations to complex multi-step production workflows.

## Core Entities

Core entities represent the persistent, physical, and conceptual objects in a winery's operation. These are the long-lived "things" that exist continuously and can be tracked, managed, and modified over time:

- Vineyard blocks that produce grapes year after year
- Wine batches that evolve through the winemaking process
- Fermentation vessels that hold wine across multiple uses
- Wine profiles that define the target characteristics
- Work orders that coordinate operational activities
- Bottling lots that represent a discrete set of bottled wine

### 1. Vineyard Block

**Purpose**: Serves as the foundational unit of grape production and tracking in the system. A Vineyard Block enables winemakers to:

- Monitor and manage distinct sections of their vineyard with unique characteristics
- Track the growth and harvest of different grape varietals in specific locations
- Record and analyze harvest yields across multiple vintage years
- Maintain historical performance data for better future planning
- Enable precise allocation of grapes to different wine productions

**Relationships**:

- Has multiple Intake Records per vintage year
- Contains one or multiple Grape Varietals
- Subject of vineyard-related Work Orders

### 2. Wine Batch

**Purpose**: Acts as the central tracking unit for wine production, enabling winemakers to:

- Manage the complete lifecycle of wine production from grape processing to finished product
- Document the evolution of both single varietal wines and complex blends
- Track the wine's journey through various production stages and vessels
- Maintain detailed records of all winemaking decisions and interventions
- Ensure traceability from source grapes to final bottle
- Support quality control through consistent process management

**Relationships**:

- Receives grapes through Intake Events
- Connects to Vessels through Transfer Events
- Connects to other Wine Batches through Blending Events
- Optionally associated with a Wine Profile
- Subject of winery-related Work Orders
- Links to Bottling Lots via Bottling Event for final packaging

**Constraints**:

- Wine Batches with attached Wine Profiles cannot be blended

### 3. Vessel

**Purpose**: Provides comprehensive management of physical wine storage spaces, allowing winemakers to:

- Monitor and control the environment where wine processing, fermentation, aging, and storage takes place
- Optimize vessel usage through real-time capacity and availability tracking
- Coordinate and document movements of wine between different vessels
- Maintain vessel-specific histories for quality assurance
- Plan and schedule vessel maintenance and cleaning
- Ensure proper matching of wines to appropriate vessel types and functions

**Vessel types and functions**:

- **Fermenting**

  - Active fermentation monitoring
  - Temperature control requirements
  - Higher cleaning frequency
  - Specific monitoring for fermentation activity
  - CO2 management considerations

- **Aging**

  - Material interaction tracking (oak, concrete, etc.)
  - Long-term storage parameters
  - Maintenance needs (topping up, rotation)
  - Environmental stability monitoring
  - Material-specific characteristics tracking

- **Blending**

  - Component ratio management
  - Mixing capability requirements
  - Short-term holding parameters
  - Volume reconciliation tracking
  - Blend homogenization monitoring

- **Storing**
  - Environmental stability control
  - Inventory management
  - Wine preservation parameters
  - Volume tracking
  - Quality maintenance monitoring

**Vessel Characteristics**:

- Physical properties (material, size, shape)
- Current function(s)
- Capacity and fill level
- Location and position
- Maintenance history
- Current contents
- Environmental controls
- Cleaning status

**Relationships**:

- Connected to Wine Batches through Transfer Records
- Subject of vessel-specific Work Orders

### 4. Wine Profile

**Purpose**: Establishes and maintains the quality and style objectives for wines, enabling winemakers to:

- Define clear targets for wine characteristics and quality parameters
- Create consistent standards for wine production across multiple vintages
- Guide decision-making throughout the winemaking process
- Track progress towards desired wine characteristics
- Maintain flexibility for style evolution based on production realities
- Document the relationship between intended and actual wine characteristics
- Support the development of new wine styles and products

**Implementation Timing**:

- Wine Profiles are not required until the Bottling Event

**Relationships**:

- Optionally associated with multiple Wine Batches
- Associated with many Bottling Lots
- Maintains complete production history through associated Work Orders
- Serves as quality verification standard for Bottling Lots

**Constraints**:

- Wine Batches with attached Wine Profiles cannot be blended

### 5. Bottling Lot

**Purpose**: Represents a discrete set of bottled wine from a specific bottling run, enabling wineries to:

- Track finished wine inventory by specific bottling dates and runs
- Maintain traceability from bottle to source wine batch
- Manage distribution and sales of bottled wine
- Support quality control and recall procedures if needed
- Track bottle-specific attributes (bottle type, closure, label details)
- Manage compliance with regulatory requirements
- Monitor aging potential and recommended consumption windows
- Access complete wine history including:
  - Original vineyard blocks and harvest details
  - All vessel movements and storage conditions
  - Every blending operation and component ratios
  - All treatments and additions
  - Complete chemical analysis history
  - All work orders performed throughout production

**Relationships**:

- Created via Bottling Event
- Links back to source Wine Batch
- Must have an associated Wine Profile
- Subject of inventory-related Work Orders
- Maintains complete production lineage through associated records

### 6. Work Order

**Purpose**: Orchestrates and documents all operational activities in both vineyard and winery, enabling teams to:

- Plan and execute tasks across the entire winemaking process
- Coordinate work among multiple team members efficiently
- Maintain detailed records of all operations and interventions
- Ensure consistency in recurring processes through templated procedures
- Track task completion and timing for quality control
- Create audit trails for compliance and certification purposes
- Capture institutional knowledge through standardized processes
- Support real-time collaboration between vineyard and winery teams

**Relationships**:

- Can be associated with any Core Entity
- Can lead to the creation of an Event Record
- Can be assigned to one or more team members
- Creates or updates various record types upon completion

## Production Events

Production events capture specific moments of change or activity in the winemaking journey. These are immutable snapshots that document when and how core entities interact or transform:

- Intake events documenting when grapes move from vineyard to winery, tracking grape-to-must conversion
- Transfer events showing wine movements between vessels
- Blending events capturing the combination of wine batches
- Bottling events documenting the packaging of wine into bottles

### 1. Intake Event

**Purpose**: Documents the journey of grapes from vineyard to initial wine batch, capturing:

- Harvest details
  - Timing and quantity of grape harvests
  - Vineyard block source
  - Yield records for vineyard management
  - Vintage year association
- Processing details
  - Conversion of grapes to must/juice
  - Weight and volume measurements
  - Processing method and timing
  - Processing losses
  - Quality parameters

**Relationships**:

- Links one Vineyard Block to one Wine Batch
- Associated with specific vintage year
- Subject of intake-related Work Orders

### 2. Transfer Event

**Purpose**: Captures movement of juice/wine between vessels, including:

- Source and destination vessels
- Quantities transferred
- Losses during transfer
- Timing of movements
- Quality checks

**Additional Considerations by Vessel Type**:

- Fermentation Tank Transfers

  - Temperature control requirements
  - Active fermentation status
  - Cleaning/sanitization needs pre-transfer

- Aging Vessel Transfers

  - Topping up requirements
  - Barrel-specific characteristics tracking
  - Age/use count of barrel

- Storage/Blending Tank Transfers
  - Volume reconciliation
  - Blend component tracking
  - Tank preparation requirements

**Relationships**:

- Links source Vessel to destination Vessel
- Associated with specific Wine Batch
- Subject of transfer-related Work Orders

### 3. Blending Event

**Purpose**: Documents the combination of different wine batches, tracking:

- Source batches and quantities
- Resulting new batch
- Blending ratios
- Timing of blend
- Pre and post-blend measurements

**Relationships**:

- Links multiple source Wine Batches to new Wine Batch
- May be associated with Wine Profile
- Subject of blending-related Work Orders

### 4. Bottling Event

**Purpose**: Documents the final stage of wine production when wine is packaged for distribution, tracking:

- Source wine batch and vessel
- Bottle specifications (size, type)
- Quantity bottled and losses
- Lot numbers and tracking codes
- Quality control measurements
- Packaging details (labels, closures)
- Date and conditions of bottling
- Final chemical analysis

**Relationships**:

- Links to source Wine Batch
- Creates Bottling Lots for inventory tracking
- Subject of bottling-related Work Orders
- Links to Wine Profile for final specification verification

### 5. Measurement Event

**Purpose**: Records specific instances of measurements or analyses, capturing:

- Measurement type and method
- Measured values and units
- Timestamp and location
- Equipment/method used
- Person performing measurement
- Quality control validations
- Compliance with specifications

**Relationships**:

- Associates measurement data with relevant Core Entity (Wine Batch, Vessel, etc.)
- Subject of measurement-related Work Orders

## Orthogonal Entities

These entities represent the organizational and access control structure that exists independently of the winemaking process but intersects with all operations:

### 1. Team

**Purpose**: Represents an organization or winery operation, enabling:

- Multi-tenant system organization
- Resource isolation between different wineries
- Shared access to winemaking resources and data
- Team-level configuration and preferences
- Consolidated reporting and analytics
- Management of team-wide processes and standards

**Relationships**:

- Has multiple Users through team memberships
- Owns all Core Entities (Vineyard Blocks, Wine Batches, etc.)
- Manages team-wide Wine Profiles
- Controls access to all team resources

### 2. User

**Purpose**: Represents an individual who interacts with the system, enabling:

- Authentication and authorization management
- Activity tracking and audit trails
- Role-based access control
- Multi-team membership support
- Personal preferences and settings
- Task assignments and notifications

**Relationships**:

- Can belong to multiple Teams
- Can be assigned Work Orders
- Has role-based permissions within each Team
- Creates and modifies records with full audit trail

---

## Key Process Flows

### 1. Harvest to Initial Processing

```
Vineyard Block → Intake Event → Wine Batch
```

- Grapes harvested from blocks are documented in Intake Event
- Same event tracks conversion to must/juice
- Wine Batch created with full traceability to source

### 2. Fermentation and Aging

```
Wine Batch → Transfer Event → Fermentation Vessel
```

- Wine movements tracked through Transfer Events
- Each vessel movement creates new Transfer Event
- Work orders document operations at each stage

### 3. Blending Process

```
Source Wine Batches → Blending Event → New Wine Batch → Wine Profile
```

- Source batch histories preserved through Blending Event
- Cannot blend Wine Batches that have an attached Wine Profile
- New batch inherits relevant histories
- Complete production record maintained in Wine Profile

### 4. Bottling Process

```
Wine Batch → Bottling Event → Bottling Lots
```

- Final quality checks performed and documented
- Wine moved from vessel to bottling line
- Bottling lots created with full traceability
- Complete production record maintained

### 5. Measurement Flow

```
(Optional Work Order) → Core Entity → Measurement Event
```

- Optional Work Order created to perform measurement
- Measurement Event records the actual values and links to relevant entity
- Results become part of entity's permanent record
- Can be used to trigger alerts or follow-up Work Orders if outside specifications

### 6. Work Order Flow

```
Creation → Assignment → Entity/Record Tagging → Completion → Historical Record
```

- Orders created for specific tasks
- Tagged to relevant entities and records
- Tracked through completion
- Becomes part of permanent production history

---

## System Rules

### 1. Record Creation Rules

- Intake Events must link to valid Vineyard Block
- Transfer Events must have valid source and destination Vessel
- Blending Events must reference existing source Wine Batches
- Bottling Events must reference existing Wine Batch
- Measurement Events must reference existing Core Entity (Wine Batch, Vessel, etc.)

### 2. Entity Relationships

- All movements of product must be documented through appropriate records
- Work Orders must be associated with relevant records they create/modify

### 3. Data Integrity

- All quantity changes must be accounted for through appropriate records
- Record traceability must be maintained through all records, from source to target, i.e.:
  - Every Vineyard Block must be traceable to resulting Bottling Lots through record chain
  - Every Bottling Lot must be traceable to source Vineyard Blocks through record chain
- All records must be timestamped and linked to creating Work Order
- Complete wine history must be accessible from any Bottling Lot, including:
  - All source materials and their origins
  - Complete chronological sequence of operations
  - Full chemical and sensory analysis history
  - All treatments, additions, and interventions
  - Environmental conditions throughout production

### 4. Capacity Management

- Vessel capacity must be validated before Transfer Event creation
- Vessel type compatibility must be verified for intended wine stage
- System must track vessel-specific attributes:
  - Fermentation tanks: temperature control status, cleaning cycles
  - Aging vessels: material type, age, use count, maintenance schedule
  - Storage/blending tanks: current contents, cleaning status
- Blending operations must verify sufficient vessel capacity
- System must maintain real-time vessel availability status by type
