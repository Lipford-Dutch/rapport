class MessageTemplatesController < ApplicationController
  def index
    @templates = MessageTemplate.ordered.to_a
  end
end
