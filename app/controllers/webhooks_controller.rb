# Owner-only Settings UI for outbound webhooks (/webhooks): create, pause/resume,
# delete, send Test Ping, inspect delivery history, and Replay past deliveries.
class WebhooksController < ApplicationController
  before_action :require_owner
  before_action :set_webhook, only: %i[ show update destroy ping replay ]

  def index
    @new_webhook = Webhook.new(active: true, event_types: [ "*" ])
    @webhooks = Webhook.ordered.to_a
    @held_counts = WebhookDelivery.held.group(:webhook_id).count
  end

  def show
    @deliveries = @webhook.deliveries.recent.limit(100).to_a
  end

  def create
    @new_webhook = Webhook.new(webhook_params.merge(created_by: current_user))
    if @new_webhook.save
      @created_webhook = @new_webhook
      @created_secret = @new_webhook.revealed_secret
      @new_webhook = Webhook.new(active: true, event_types: [ "*" ])
      @webhooks = Webhook.ordered.to_a
      @held_counts = WebhookDelivery.held.group(:webhook_id).count
      render :index, status: :created
    else
      @webhooks = Webhook.ordered.to_a
      @held_counts = WebhookDelivery.held.group(:webhook_id).count
      render :index, status: :unprocessable_content
    end
  end

  def update
    if @webhook.update(webhook_params)
      redirect_to webhook_path(@webhook), notice: "Updated webhook \"#{@webhook.name}\".", status: :see_other
    else
      @deliveries = @webhook.deliveries.recent.limit(100).to_a
      render :show, status: :unprocessable_content
    end
  end

  def destroy
    name = @webhook.name
    @webhook.destroy!
    redirect_to webhooks_path, notice: "Deleted webhook \"#{name}\".", status: :see_other
  end

  def ping
    @webhook.enqueue_ping!(by: current_user)
    redirect_to webhook_path(@webhook), notice: "Queued test ping for \"#{@webhook.name}\".", status: :see_other
  end

  def replay
    delivery = @webhook.deliveries.find(params[:delivery_id])
    delivery.replay!
    redirect_to webhook_path(@webhook), notice: "Queued replay of #{delivery.event_type}.", status: :see_other
  end

  private
    def set_webhook
      @webhook = Webhook.find(params[:id])
    end

    def webhook_params
      permitted = params.require(:webhook).permit(:name, :url, :active, :event_types_text, event_types: [])
      if permitted.key?(:event_types_text)
        permitted[:event_types] = permitted.delete(:event_types_text).to_s.split(/[,\s]+/).reject(&:empty?)
      end
      permitted
    end
end
