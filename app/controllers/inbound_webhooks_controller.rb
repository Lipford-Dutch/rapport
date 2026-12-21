# Owner-only Settings UI for inbound lead capture webhooks (/inbound_webhooks).
class InboundWebhooksController < ApplicationController
  before_action :require_owner
  before_action :set_inbound_webhook, only: %i[ update destroy ]

  def index
    @new_inbound_webhook = InboundWebhook.new(active: true, create_activity: true)
    load_form_options
    @inbound_webhooks = InboundWebhook.includes(:default_owner, :default_pipeline, :default_stage).ordered.to_a
  end

  def create
    @new_inbound_webhook = InboundWebhook.new(inbound_webhook_params)
    @new_inbound_webhook.enable_signing_secret! if ActiveModel::Type::Boolean.new.cast(params[:require_signature])

    if @new_inbound_webhook.save
      @created_inbound_webhook = @new_inbound_webhook
      @created_signing_secret = @new_inbound_webhook.revealed_signing_secret
      @new_inbound_webhook = InboundWebhook.new(active: true, create_activity: true)
      load_form_options
      @inbound_webhooks = InboundWebhook.includes(:default_owner, :default_pipeline, :default_stage).ordered.to_a
      render :index, status: :created
    else
      load_form_options
      @inbound_webhooks = InboundWebhook.includes(:default_owner, :default_pipeline, :default_stage).ordered.to_a
      render :index, status: :unprocessable_content
    end
  end

  def update
    if @inbound_webhook.update(inbound_webhook_params)
      redirect_to inbound_webhooks_path, notice: "Updated inbound webhook \"#{@inbound_webhook.name}\".", status: :see_other
    else
      redirect_to inbound_webhooks_path, alert: @inbound_webhook.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    name = @inbound_webhook.name
    @inbound_webhook.destroy!
    redirect_to inbound_webhooks_path, notice: "Deleted inbound webhook \"#{name}\".", status: :see_other
  end

  private
    def set_inbound_webhook
      @inbound_webhook = InboundWebhook.find(params[:id])
    end

    def load_form_options
      @users = User.active.ordered.to_a
      @pipelines = Pipeline.active.includes(:stages).ordered.to_a
    end

    def inbound_webhook_params
      permitted = params.require(:inbound_webhook).permit(
        :name, :active, :default_owner_id, :default_pipeline_id, :default_stage_id,
        :default_tags_text, :create_deal, :create_activity, :on_existing_contact, :accept_legacy_signatures
      )
      if permitted.key?(:default_tags_text)
        permitted[:default_tags] = permitted.delete(:default_tags_text).to_s.split(",").map(&:strip).reject(&:empty?)
      end
      permitted
    end
end
