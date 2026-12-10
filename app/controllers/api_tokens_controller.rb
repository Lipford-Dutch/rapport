# Self-service API & agent tokens for every active member, plus workspace-wide
# visibility and revocation for owners. Plaintext tokens are rendered once on
# creation and never stored in the database or session cookie.
class ApiTokensController < ApplicationController
  EXPIRY_PRESETS = {
    "never" => nil,
    "30d" => 30,
    "90d" => 90,
    "365d" => 365
  }.freeze

  def index
    @new_token = current_user.api_tokens.new(access_level: "read_write")
    load_token_lists
  end

  def create
    @new_token = current_user.api_tokens.new(token_params)
    @new_token.expires_at = resolve_expires_at(params[:expires_in])

    if @new_token.save
      @created_token = @new_token
      @created_plaintext = @new_token.plaintext_token
      @new_token = current_user.api_tokens.new(access_level: "read_write")
      load_token_lists
      render :index, status: :created
    else
      load_token_lists
      render :index, status: :unprocessable_content
    end
  end

  def revoke
    token = find_revocable_token
    token.revoke!
    redirect_to api_tokens_path, notice: "Revoked token \"#{token.name}\".", status: :see_other
  end

  private
    def load_token_lists
      @own_tokens = current_user.api_tokens.ordered.to_a
      if current_user.owner?
        @team_tokens = ApiToken.includes(:user).where.not(user_id: current_user.id).ordered.to_a
      end
    end

    def find_revocable_token
      if current_user.owner?
        ApiToken.find(params[:id])
      else
        current_user.api_tokens.find(params[:id])
      end
    end

    def token_params
      params.require(:api_token).permit(:name, :agent_label, :access_level)
    end

    def resolve_expires_at(preset)
      days = EXPIRY_PRESETS[preset.to_s]
      days ? Time.current + days.days : nil
    end
end
