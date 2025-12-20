class StripeController < ApplicationController
    require "stripe"
    before_action :set_stripe_key
    before_action :set_team, only: [ :create, :cancel_subscription ]
    skip_authentication only: [ :webhook ]
    # skip_before_action :verify_authenticity_token, only: :webhook


    def webhook
      payload    = request.body.read
      sig_header = request.env["HTTP_STRIPE_SIGNATURE"]
      webhook_secret = ENV["STRIPE_WEBHOOK_SECRET"]

      event = Stripe::Webhook.construct_event(payload, sig_header, webhook_secret)

      case event.type
      when "customer.subscription.created",
           "checkout.session.completed"
        upsert_subscription(event.data.object)
      when "customer.subscription.updated"
        handle_update_subscription(event.data.object)
      when "customer.subscription.deleted"
        handle_subscription_cancellation(event.data.object)
      when "invoice.paid"
        mark_paid(event.data.object)
      when "invoice.payment_failed"
        mark_past_due(event.data.object)
      end

      head :ok
    rescue JSON::ParserError, Stripe::SignatureVerificationError => e
      Rails.logger.warn("⚠️  Stripe webhook error: #{e.message}")
      head :bad_request
    end


    def index
      prices = Stripe::Price.list(
        active: true,
        expand: [ "data.product" ],
        type: "recurring"
      )
      puts "prices: #{prices}"

      subscription_options = prices.data.map do |price|
        product = price.product
        {
          id: price.id,
          name: product.name,
          description: product.description,
          amount: price.unit_amount,
          currency: price.currency,
          interval: price.recurring.interval,
          interval_count: price.recurring.interval_count,
          # features: product.metadata.features&.split(',') || [],
          trial_period_days: price.recurring.trial_period_days
        }
      end

      render json: { subscription_options: subscription_options }
    rescue Stripe::StripeError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def cancel_subscription
      config          = @team.ensure_config
      subscription_id = config.subscription_id

      return render(json: { error: "No active subscription" }, status: 404) unless subscription_id

      Stripe::Subscription.cancel(subscription_id)

      config.update!(
        subscription_status: "canceled",                 # "canceled" or "active"
        subscription_id: subscription_id
      )

      render json: { message: "Subscription canceled" }
    rescue Stripe::StripeError => e
      render json: { error: e.message }, status: 422
    end


    def create
      existing_customers = Stripe::Customer.list(email: params[:email], limit: 1)
      customer = existing_customers.data.first || Stripe::Customer.create({ email: params[:email] })

      session = Stripe::Checkout::Session.create(
        mode: "subscription",
        customer: customer.id,          # omit if you just created `customer`
        line_items: [
          { price: params[:price_id], quantity: 1 }
        ],
        # Optional: add a one‑time setup fee on the first invoice
        # line_items: [
        #   { price: 'price_setup_fee', quantity: 1, adjustable_quantity: {enabled: false} },
        #   { price: 'price_recurring',  quantity: params[:seats] }
        # ],
        allow_promotion_codes: true,
        automatic_tax: { enabled: true },
        billing_address_collection: "required",        # show address fields
        customer_update: { address: "auto" },
        subscription_data: {
          metadata: {
            plan_tier: "pro",
            team_id: @team.id
          },
          trial_period_days: 14               # or trial_end: Time.at(...)
        },
        metadata: {
          team_id: @team.id
        },
        success_url: params[:success_url] || "#{root_url}team-settings/billing/success?session_id={CHECKOUT_SESSION_ID}",
        cancel_url:  params[:cancel_url] || "#{root_url}team-settings/billing/cancel"
      )

      # Update team config with customer ID
      @team.ensure_config.update!(
        stripe_customer_id: customer.id
      )

      render json: { url: session.url }
    rescue Stripe::StripeError => e
      render json: { error: e.message }, status: 422
    end


    def update_subscription
      existing_customers = Stripe::Customer.list(email: params[:email], limit: 1)
      customer = existing_customers.data.first || Stripe::Customer.create({ email: params[:email] })

      session = Stripe::BillingPortal::Session.create(
        customer: customer.id,
        return_url: "#{root_url}team-settings/billing/success?session_id={CHECKOUT_SESSION_ID}",
      )


      render json: { url: session.url }
    rescue Stripe::StripeError => e
      render json: { error: e.message }, status: 422
    end

    private

    def set_stripe_key
      Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
    end

    def set_team
      @team = Team.find(params[:team_id])
    end

    def upsert_subscription(subscription)
      team_id = subscription.metadata.team_id
      return unless team_id

      team = Team.find(team_id)
      team_config = team.ensure_config

      team_config.update!(
        subscription_id: subscription.id,
        subscription_status: subscription.status
      )
    end

    def handle_update_subscription(subscription)
      team_id = subscription.metadata.team_id
      return unless team_id

      team = Team.find(team_id)
      team_config = team.ensure_config

      team_config.update!(
        subscription_id: subscription.id,
        subscription_status: subscription.status
      )
    end

    def handle_subscription_cancellation(subscription)
      team_id = subscription.metadata.team_id
      return unless team_id

      team = Team.find(team_id)
      team_config = team.ensure_config

      team_config.update!(
        subscription_id: subscription.id,
        subscription_status: "canceled"
      )
    end

    def mark_paid(invoice)
      subscription = Stripe::Subscription.retrieve(invoice.subscription)
      team_id = subscription.metadata.team_id
      return unless team_id

      team = Team.find(team_id)
      team_config = team.ensure_config

      team_config.update!(
        subscription_status: "active",
        subscription_id: subscription.id
      )
    end

    def mark_past_due(invoice)
      subscription = Stripe::Subscription.retrieve(invoice.subscription)
      team_id = subscription.metadata.team_id
      return unless team_id

      team = Team.find(team_id)
      team_config = team.ensure_config

      team_config.update!(
        subscription_status: "past_due",
        subscription_id: subscription.id
      )
    end
end
