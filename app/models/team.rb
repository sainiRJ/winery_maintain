# The Team model represents a winery organization and provides multi-tenant isolation.
#
# Teams are the top-level organizational unit that own and manage all winemaking
# resources.
#
# Key Associations:
# - Users: Team members with different permission levels (owners, admins, members, viewers)
# - Resources: All core winemaking entities belong to a specific team
#
# Deleting a team will automatically delete all of its associated resources.
class Team < ApplicationRecord
  has_many :team_memberships,
    dependent: :destroy
  has_many :team_invitations,
    dependent: :destroy
  has_one :config,
    class_name: TeamConfig.name,
    dependent: :destroy

  has_many :users,
    through: :team_memberships
  has_many :owners, -> { owners },
    through: :team_memberships,
    source: :user
  has_many :admins, -> { admins },
    through: :team_memberships,
    source: :user
  has_many :members, -> { members },
    through: :team_memberships,
    source: :user
  has_many :viewers, -> { viewers },
    through: :team_memberships,
    source: :user

  has_many :chats,
    dependent: :destroy
  has_many :vineyard_blocks,
    dependent: :destroy
  has_many :wine_profiles,
    dependent: :destroy
  has_many :vessels,
    dependent: :destroy
  has_many :wine_batches,
    dependent: :destroy
  has_many :intake_events,
    through: :wine_batches
  has_many :transfer_events,
    through: :wine_batches
  has_many :blending_events,
    through: :wine_batches,
    source: :originating_blending_event
  has_many :blending_drafts,
    dependent: :destroy
  has_many :wine_batch_splits,
    -> { distinct },
    through: :wine_batches,
    source: :wine_batch_splits
  has_many :bottling_lots,
    dependent: :destroy
  has_many :bottling_events,
    through: :bottling_lots
  has_many :measurements,
    dependent: :destroy

  has_many :sensory_evaluations,
    dependent: :destroy

  has_many :work_orders,
    dependent: :destroy
  has_one :profile,
    class_name: TeamProfile.name,
    dependent: :destroy

  validates :name,
    presence: true

  def ensure_config
    config || create_default_config
  end

  private

  def create_default_config
    create_config!
  end
end
