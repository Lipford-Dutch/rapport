# Message templates: listed, written, edited, archived and restored by any
# member. A template is never deleted; archiving hides it from the composer.
class MessageTemplatesController < ApplicationController
  before_action :set_template, only: %i[ edit update archive restore ]

  def index
    @show_archived = params[:archived] == "1"
    scope = @show_archived ? MessageTemplate.archived : MessageTemplate.active
    @templates = scope.ordered.to_a
    @active_count = MessageTemplate.active.count
    @archived_count = MessageTemplate.archived.count
  end

  def new
    @message_template = MessageTemplate.new(kind: "email")
  end

  def create
    @message_template = MessageTemplate.new(template_params)
    if @message_template.save
      redirect_to templates_path, notice: "Added the template #{@message_template.name}."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @message_template.update(template_params)
      redirect_to templates_path(archived: (@message_template.archived? ? "1" : nil)), notice: "Saved the template #{@message_template.name}."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @message_template.archive!
    redirect_to templates_path, notice: "Archived the template #{@message_template.name}."
  end

  def restore
    @message_template.restore!
    redirect_to templates_path(archived: "1"), notice: "Restored the template #{@message_template.name}."
  end

  private
    def set_template
      @message_template = MessageTemplate.find(params[:id])
    end

    def template_params
      params.require(:message_template).permit(:name, :kind, :subject, :body)
    end
end
