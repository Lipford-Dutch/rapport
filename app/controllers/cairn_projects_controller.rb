# Start a Cairn project from a won deal (Link v1 SPEC §11.2): only from this
# form, never from imports, automations or the act of winning.
class CairnProjectsController < ApplicationController
  before_action :set_deal_and_connection

  def new
    @members = User.active.order(:name, :id)
  end

  def create
    link, skipped = Rapport::Link::Links.start_cairn_project!(
      deal: @deal, connection: @connection, name: params[:name], template_id: params[:template_id],
      member_emails: Array(params[:member_emails]), by: current_user
    )
    notice = "Started the Cairn project #{link.title}."
    notice += " Cairn has no active person for #{skipped.to_sentence}." if skipped.any?
    redirect_to @deal, notice: notice, status: :see_other
  rescue Rapport::Link::Links::Failed => e
    redirect_to new_deal_cairn_project_path(@deal, connection_id: @connection.id), alert: e.message, status: :see_other
  end

  private
    def set_deal_and_connection
      @deal = Deal.find(params[:deal_id])
      @connection = LinkConnection.active.find(params[:connection_id])
      return if @deal.won? && @connection.can_start_cairn_projects?

      redirect_to @deal, alert: "A Cairn project can be started only from a won deal on an active Cairn connection.", status: :see_other
    end
end
