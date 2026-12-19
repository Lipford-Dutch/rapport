# Settings -> Connected apps (owner only, Link v1 SPEC §2.2, §5, §6): mint a
# pairing code for another app, or pair with one by its address and code;
# pause, resume, disconnect or forget a connection; and Rapport's own
# connection setting, share_deal_value.
class ConnectedAppsController < ApplicationController
  before_action :require_owner
  before_action :set_connection, only: %i[ update destroy pause resume disconnect forget ]

  def index
    load_index
  end

  # Issuer: a one-use code, shown once with this install's origin.
  def pairing_codes
    options = pairing_options
    @minted_code = LinkPairingCode.mint!(
      scopes: options[:scopes], allow_private: options[:allow_private], receives_push: options[:receives_push],
      local_origin: Rapport::Link::Pairing.local_origin(request.base_url),
      local_server_origin: options[:server_origin], by: current_user
    )
    load_index
    render :index, status: :created
  rescue Rapport::Link::Pairing::Failed, Rapport::Link::Origin::Invalid => e
    redirect_to connected_apps_path, alert: e.message, status: :see_other
  end

  # Initiator: pair with another app by its address and code.
  def connect
    options = pairing_options
    connection = Rapport::Link::Pairing.initiate!(
      origin: params[:origin], code: params[:code], scopes: options[:scopes],
      allow_private: options[:allow_private], receives_push: options[:receives_push],
      local_origin: Rapport::Link::Pairing.local_origin(request.base_url),
      local_server_origin: options[:server_origin], by: current_user
    )
    redirect_to connected_apps_path, notice: "Connected to #{connection.label}.", status: :see_other
  rescue Rapport::Link::Pairing::Failed, Rapport::Link::Origin::Invalid => e
    redirect_to connected_apps_path, alert: e.message, status: :see_other
  end

  def update
    @connection.update!(share_deal_value: params.dig(:link_connection, :share_deal_value) == "1")
    redirect_to connected_apps_path, notice: "Saved the settings for #{@connection.label}.", status: :see_other
  end

  def pause
    @connection.pause!("owner")
    redirect_to connected_apps_path, notice: "Paused #{@connection.label}. Nothing is sent until you resume it.", status: :see_other
  end

  def resume
    @connection.resume!
    redirect_to connected_apps_path, notice: "Resumed #{@connection.label}.", status: :see_other
  rescue Rapport::Link::Client::Failure => e
    @connection.record_error!(e.message)
    redirect_to connected_apps_path, alert: "Could not resume #{@connection.label}: #{e.message}", status: :see_other
  end

  def disconnect
    @connection.disconnect!
    redirect_to connected_apps_path, notice: "Disconnected #{@connection.label}. Its links now show as plain addresses.", status: :see_other
  end

  # On a restored copy: revoke here only, without telling the live peer.
  def forget
    @connection.forget!
    redirect_to connected_apps_path, notice: "Forgot #{@connection.label} on this install only.", status: :see_other
  end

  # Removes a revoked (or orphaned) connection and its links for good.
  def destroy
    unless @connection.revoked?
      redirect_to connected_apps_path, alert: "Disconnect #{@connection.label} before deleting it.", status: :see_other
      return
    end
    label = @connection.label
    @connection.destroy!
    redirect_to connected_apps_path, notice: "Deleted #{label}.", status: :see_other
  end

  private
    def set_connection
      @connection = LinkConnection.find(params[:id])
    end

    def load_index
      @connections = LinkConnection.ordered.to_a
      @open_codes = LinkPairingCode.outstanding.order(created_at: :desc).to_a
      @local_origin = begin
        Rapport::Link::Pairing.local_origin(request.base_url)
      rescue Rapport::Link::Pairing::Failed => e
        @origin_problem = e.message
        nil
      end
    end

    def pairing_options
      {
        scopes: Array(params[:scopes]).map(&:to_s) & Rapport::Link::OFFERED_SCOPES,
        allow_private: params[:allow_private] == "1",
        receives_push: params[:receives_push] == "1",
        server_origin: params[:server_origin].presence && Rapport::Link::Origin.normalize!(params[:server_origin], server: true)
      }
    end
end
