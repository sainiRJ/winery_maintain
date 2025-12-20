class TeamInvitation < ApplicationRecord
  belongs_to :team

  enum :status, { pending: "pending", accepted: "accepted", expired: "expired" }, default: "pending"

  validates :name, presence: true
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :role, presence: true, inclusion: { in: %w[owner admin member viewer] }
  validates :status, presence: true

  scope :pending, -> { where(status: :pending) }
  scope :for_email, ->(email) { where(email: email) }
  scope :for_team, ->(team_id) { where(team_id: team_id) }

  def expired?
    created_at < 7.days.ago
  end

  def mark_expired!
    update!(status: :expired) if expired?
  end
end
