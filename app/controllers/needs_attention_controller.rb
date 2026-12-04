# Overdue and due-today tasks, and open deals with no open task.
class NeedsAttentionController < ApplicationController
  def show
    @today = Date.current
    @tasks = Task.needs_attention(@today).ordered.includes(:owner, :subject)
    @deals = Deal.without_next_task.includes(:contact, :owner, :stage).order(updated_at: :desc, id: :desc)
  end
end
