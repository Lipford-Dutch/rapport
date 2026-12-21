# Lightweight reports for one pipeline over a period (?pipeline=, ?range=),
# for everyone's deals or one member's (?owner=me or a member's id). Each
# table also downloads as CSV (?table=, format csv), its rows as shown.
class ReportsController < ApplicationController
  include PipelineSelectable

  def show
    select_pipeline(allow_archived: true)
    @range = Rapport::Reports::Summary.normalize_range(params[:range])
    @members = User.active.ordered.to_a
    @owner = report_owner
    @report = Rapport::Reports::Summary.new(pipeline: @pipeline, range: @range, owner: @owner)
    @drill = Rapport::Reports::DrillDown.new(@report, owner_filter: owner_filter)

    respond_to do |format|
      format.html
      format.csv { send_table }
    end
  end

  private
    # nil for everyone; the signed-in member for "me"; else an active member by id.
    def report_owner
      @owner_param = params[:owner].to_s
      return current_user if @owner_param == "me"

      @members.find { |member| member.id.to_s == @owner_param }.tap { |found| @owner_param = "" unless found }
    end

    def owner_filter
      return unless @owner

      @owner_param == "me" ? "owner|eq|@me" : "owner_email|eq|#{@owner.email_address}"
    end

    def send_table
      table = Rapport::Reports::Tables.new(@report)
      key = params[:table].to_s
      return head(:not_found) unless table.keys.include?(key)

      filename = "report-#{key}-#{@pipeline&.key}-#{@range}-#{Date.current.iso8601}.csv"
      send_data table.csv(key), type: "text/csv; charset=utf-8", filename: filename
    end
end
