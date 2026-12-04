# A record that carries a timeline of activities and tasks (contacts, companies, deals).
module Trackable
  extend ActiveSupport::Concern

  included do
    has_many :activities, -> { order(occurred_at: :desc, id: :desc) }, as: :subject, dependent: :destroy
    has_many :tasks, as: :subject, dependent: :nullify
  end

  def timeline
    activities.includes(:user)
  end

  def open_tasks
    tasks.open.ordered.includes(:owner)
  end
end
