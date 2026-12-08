# A record that carries a timeline of activities and tasks (contacts, companies, deals).
module Trackable
  extend ActiveSupport::Concern

  included do
    has_many :activities, -> { order(occurred_at: :desc, id: :desc) }, as: :subject, dependent: :destroy
    has_many :tasks, as: :subject, dependent: :nullify
  end

  # The newest member-written activity (system entries and field edits do not
  # count). Written without touching updated_at or running validations.
  def refresh_last_activity!
    return unless persisted?

    latest = Activity.where(subject: self, system_entry: false).maximum(:occurred_at)
    update_columns(last_activity_at: latest) unless last_activity_at == latest
  end

  def timeline
    activities.includes(:user)
  end

  def pinned_activities
    Activity.where(subject: self).pinned.includes(:user)
  end

  def open_tasks
    tasks.open.ordered.includes(:owner)
  end
end
