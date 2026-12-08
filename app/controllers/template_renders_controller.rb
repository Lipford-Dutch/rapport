# One active message template filled in for a contact, company or deal: the
# composer's "Use template" picker loads it into a Turbo Frame.
class TemplateRendersController < ApplicationController
  include SubjectLookup

  def show
    @subject = find_subject
    @message_template = MessageTemplate.active.find(params[:id])
    @rendered = @message_template.render_for(@subject, user: Current.user)
  end
end
