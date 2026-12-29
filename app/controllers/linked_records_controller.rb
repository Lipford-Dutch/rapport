# The links of a deal or company to records in connected apps (Link v1 SPEC
# §7, §11.3): the rail panel, loaded lazily after the page so a slow or
# unreachable app never holds the page up, and linking or unlinking a record.
class LinkedRecordsController < ApplicationController
  before_action :set_subject

  def index
    @links = LinkedRecord.for_subject(@subject).to_a
    Rapport::Link::PreviewFetcher.refresh(@links.select(&:accepted?))
    @connections = LinkConnection.active.ordered.select { |c| c.granted_by_peer?("previews:read") }
    render partial: "linked_records/frame", locals: { subject: @subject, links: @links, connections: @connections }
  end

  def create
    connection = LinkConnection.active.find(params[:connection_id])
    link = Rapport::Link::Links.attach!(subject: @subject, connection: connection, url: params[:url], by: current_user)
    redirect_to @subject, notice: "Linked #{link.title}.", status: :see_other
  rescue Rapport::Link::Links::Failed => e
    redirect_to @subject, alert: e.message, status: :see_other
  end

  def approve
    link = LinkedRecord.for_subject(@subject).pending.find(params[:id])
    if (connection = link.link_connection).revoked?
      return redirect_to @subject, alert: "#{connection.peer_name} is no longer connected.", status: :see_other
    end

    Rapport::Link::Links.approve!(link, by: current_user)
    redirect_to @subject, notice: "Approved link to #{link.title}.", status: :see_other
  end

  def destroy
    link = LinkedRecord.for_subject(@subject).find(params[:id])
    declined = link.pending? && !link.link_connection.revoked?
    Rapport::Link::Links.detach!(link, by: current_user)
    notice = declined ? "Declined link to #{link.title}." : "Unlinked #{link.title}."
    redirect_to @subject, notice: notice, status: :see_other
  end

  private
    def set_subject
      @subject = params[:deal_id] ? Deal.find(params[:deal_id]) : Company.find(params[:company_id])
    end
end
