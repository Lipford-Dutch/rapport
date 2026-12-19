# Applies one Link v1 event a peer sent, after the receiver has replied
# (SPEC §8.2 step 5: heavy work happens after the reply).
class LinkEventJob < ApplicationJob
  queue_as :default

  def perform(received_event_id)
    received = LinkReceivedEvent.includes(:link_connection).find_by(id: received_event_id)
    Rapport::Link::Inbound.process(received) if received
  end
end
