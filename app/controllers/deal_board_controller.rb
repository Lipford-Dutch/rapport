# The open-stage board for one pipeline (?pipeline=<key>, the primary one by
# default), for everyone or one owner (?owner=me|<id>). A move, a win or a loss
# answers with Turbo Streams that re-render the columns involved.
class DealBoardController < ApplicationController
  include PipelineSelectable

  OUTCOMES = %w[won lost].freeze

  helper_method :owner_param

  def show
    select_pipeline
    @pipeline_views = Rapport::Views::PipelineViews.new(@pipeline, pipelines: @pipelines)
    @owners = User.active.or(User.where(id: board_owner&.id)).where.not(id: Current.user.id).order(:name, :id)
    board = DealBoard.new(@pipeline, owner: board_owner)
    @stages = board.stages
    @columns = board.columns
    @board_empty = @columns.all?(&:empty?)
    @lost_reasons = LostReasons.for(@pipeline)
  end

  def update
    @deal = Deal.active.open.find(params[:id])
    @outcome = params[:outcome].presence_in(OUTCOMES)
    from = @deal.stage
    to = @deal.pipeline.stages.find_by(id: params[:stage_id]) unless @outcome
    done = change_deal(to)

    board = DealBoard.new(@deal.pipeline, owner: board_owner)
    @stages = board.stages
    @board_empty = done && @outcome.present? && board.empty?
    @columns = @board_empty ? board.columns : board.columns(only: [ from, (to if done) ].compact.uniq)
    @focus_stage = from if done && @outcome
    @alert = @deal.errors.full_messages.to_sentence.presence
    @notice = done_notice(to) if done
    respond_to do |format|
      format.turbo_stream { render status: (@alert ? :unprocessable_entity : :ok) }
      format.html do
        redirect_to deal_board_path(pipeline_param(@deal.pipeline).merge(owner_param)), **(@alert ? { alert: @alert } : { notice: @notice }), status: :see_other
      end
    end
  end

  private
    # Moves the deal to a stage, or marks it won or lost; false when refused.
    def change_deal(to)
      case @outcome
      when "won" then @deal.win!
      when "lost" then @deal.lose!(reason: params[:lost_reason].to_s)
      else
        if to.nil?
          @deal.errors.add(:stage, "must belong to the #{@deal.pipeline.name} pipeline")
          return false
        end
        @deal.move_to!(to)
      end
      true
    rescue ActiveRecord::RecordInvalid
      false
    end

    def done_notice(to)
      case @outcome
      when "won" then "Marked #{@deal.name} as won."
      when "lost" then "Marked #{@deal.name} as lost."
      else "Moved #{@deal.name} to #{to.name}."
      end
    end

    # The member whose deals the board shows: "me", or a member's id; nil for everyone.
    def board_owner
      return @board_owner if defined?(@board_owner)

      value = params[:owner].to_s
      @board_owner =
        if value == "me" then Current.user
        elsif value.match?(/\A\d+\z/) then User.find_by(id: value)
        end
    end

    # The URL parameter that keeps the owner filter; none for everyone.
    def owner_param
      owner = board_owner
      return {} unless owner

      { owner: owner == Current.user ? "me" : owner.id.to_s }
    end
end
