class TeamMembership < ApplicationRecord
  belongs_to :team
  belongs_to :user

  # Define available roles
  enum :role, {
    owner: "owner",       # Full access + team management
    admin: "admin",       # Full access to team resources
    member: "member",     # Standard access to team resources
    viewer: "viewer"      # Read-only access
  }

  validates :role,
    presence: true,
    inclusion: { in: roles.keys, message: "is not a valid role" }
  validates :user_id,
    uniqueness: { scope: :team_id, message: "is already a member of this team" }

  scope :owners, -> { where(role: :owner) }
  scope :admins, -> { where(role: :admin) }
  scope :members, -> { where(role: :member) }
  scope :viewers, -> { where(role: :viewer) }
end
