# The User model represents an individual who interacts with the winemaking platform.
#
# Users are the primary actors in the system who perform operations and manage
# winemaking data. Each user can belong to multiple winery teams with different
# roles and permissions. Key aspects include:
#
# - Authentication and access control through team memberships
# - Role-based permissions within each team (viewer, member, admin, owner)
# - Activity tracking and audit trails for operations
# - Personal preferences and settings management
#
# Key Associations:
# - Teams: Can belong to multiple teams through team memberships
# - Identities: External authentication providers (OAuth, etc.)
# - Chats: Communication and collaboration records
#
# Roles and Permissions:
# - Owner: Full control over team, including adding/removing admins
# - Admin: Can manage most team resources and operations
# - Member: Can perform standard winemaking operations
# - Viewer: Read-only access to team data
#
# Deleting a user will automatically:
# - Delete associated identities
# - Delete associated chats
# - Delete team memberships
class User < ApplicationRecord
  has_many :identities,
    dependent: :destroy
  has_many :chats,
    dependent: :destroy
  has_many :team_memberships,
    dependent: :destroy
  has_many :teams,
    through: :team_memberships
  has_many :intake_events,
    dependent: :restrict_with_error
  has_many :transfer_events,
    dependent: :restrict_with_error
  has_many :blending_events,
    dependent: :restrict_with_error
  has_many :bottling_events,
    dependent: :restrict_with_error

  validates :email,
    presence: true,
    uniqueness: true,
    format: { with: URI::MailTo::EMAIL_REGEXP }

  validates :name,
    presence: true

  def team_role(team)
    team_memberships.find_by(team: team)&.role
  end

  def member_of?(team)
    team_memberships.exists?(team: team)
  end

  def admin_of?(team)
    team_memberships.exists?(team: team, role: [ "admin", "owner" ])
  end

  def owner_of?(team)
    team_memberships.exists?(team: team, role: "owner")
  end
end
