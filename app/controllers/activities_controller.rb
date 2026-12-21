# Logs an activity on a contact, company or deal; answers with a Turbo Stream
# that prepends the entry to the timeline and resets the composer. Members
# edit and remove their own entries (owners may remove anyone's), and anyone
# may pin an entry above its record's timeline. System entries never change.
class ActivitiesController < ApplicationController
  include SubjectLookup
  include SafeReturnPath

  before_action :set_activity, only: %i[ edit update destroy pin unpin ]
  before_action :require_editable, only: %i[ edit update ]

  def index
    @subject = find_subject
    @scope = params[:scope].presence_in(%w[all direct]) if @subject.is_a?(Company)
    @timeline_page = Activity.timeline_page(shown_timeline, before: params[:before])

    respond_to do |format|
      format.turbo_stream
      format.html
    end
  end

  def create
    @subject = find_subject
    @scope = params[:scope].presence_in(%w[all direct]) if @subject.is_a?(Company)
    @activity = @subject.activities.build(activity_params.merge(user: Current.user))
    @remind_on = params[:remind_on].to_s.strip.presence

    if save_activity_with_reminder
      unless shown_timeline.first == @activity
        @timeline_page = Activity.timeline_page(shown_timeline)
        @backdated_off_page = @timeline_page.records.none? { |entry| entry.id == @activity.id }
      end
      notice = @reminder_task ? "Activity logged and reminder set for #{@reminder_task.due_on.strftime('%b %-d, %Y')}." : "Activity logged."
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to @subject, notice: notice, status: :see_other }
      end
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
        format.html { redirect_to @subject, alert: @activity.errors.full_messages.to_sentence, status: :see_other }
      end
    end
  end

  def edit
    @return_to = safe_return_path(params[:return_to] || request.referer)
  end

  def update
    @return_to = safe_return_path(params[:return_to])
    @activity.assign_attributes(activity_params)
    if assign_occurred_at && @activity.save
      redirect_to back_path, notice: "Activity updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    unless @activity.deletable_by?(Current.user)
      return redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
    end

    @activity.destroy!
    redirect_back_or_to @activity.subject, notice: "Activity deleted.", status: :see_other
  end

  def pin
    change_pin { @activity.pin! }
  end

  def unpin
    change_pin { @activity.unpin! }
  end

  private
    def set_activity
      @activity = Activity.includes(:subject, :user).find(params[:id])
    end

    def require_editable
      return if @activity.editable_by?(Current.user)

      redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
    end

    def refusal
      if @activity.system_entry?
        "This entry was written by rapport and cannot be changed."
      else
        "Only the member who wrote this entry can change it."
      end
    end

    def change_pin
      unless @activity.pinnable?
        return redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
      end

      yield
      redirect_back_or_to @activity.subject, status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      redirect_back_or_to @activity.subject, alert: e.record.errors.full_messages.to_sentence, status: :see_other
    end

    def back_path
      @return_to || polymorphic_path(@activity.subject)
    end

    # The timeline on the page the entry was logged from.
    def shown_timeline
      @subject.is_a?(Company) && @scope != "direct" ? @subject.rolled_up_timeline : @subject.timeline
    end

    # When it happened, from the form: blank leaves it as it is (now, for a new
    # entry). False, with the error on the entry, for a time that cannot be
    # read or is still to come; a minute's grace covers a fast clock.
    def assign_occurred_at
      value = params[:activity][:occurred_at]
      return true if value.blank?

      time = parse_time(value)
      # The field holds minutes: one left alone must not trim the seconds.
      return true if time && @activity.occurred_at&.change(sec: 0) == time.change(sec: 0)

      if time.nil?
        @activity.errors.add(:base, "When is not a date and time")
      elsif time > 1.minute.from_now
        @activity.errors.add(:base, "When cannot be in the future")
      else
        @activity.occurred_at = time
        return true
      end
      false
    end

    def parse_time(value)
      Time.zone.parse(value.to_s)
    rescue ArgumentError
      nil
    end

    def save_activity_with_reminder
      return false unless assign_occurred_at

      remind_date = parse_remind_on
      return false if @remind_on.present? && remind_date.nil?

      Activity.transaction do
        return false unless @activity.save

        if remind_date
          @reminder_task = Task.create!(
            title: reminder_title,
            due_on: remind_date,
            owner: Current.user,
            subject: @subject
          )
        end
      end
      true
    end

    def parse_remind_on
      return nil if @remind_on.blank?

      Date.iso8601(@remind_on)
    rescue Date::Error
      @activity.errors.add(:base, "Remind me is not a valid date")
      nil
    end

    def reminder_title
      snippet = @activity.body.to_s.squish.truncate(80)
      "Follow up: #{snippet}"
    end

    def activity_params
      params.require(:activity).permit(:kind, :body)
    end
end
