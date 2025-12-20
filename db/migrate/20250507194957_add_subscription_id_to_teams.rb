class AddSubscriptionIdToTeams < ActiveRecord::Migration[8.0]
  def change
    add_column :team_configs, :subscription_id, :string
    add_column :team_configs, :stripe_customer_id, :string
    add_column :team_configs, :subscription_status, :string, default: 'unsubscribed', null: false
  end
end
