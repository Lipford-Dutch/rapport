# A Link v1 event a peer sent (pushed or pulled), kept by id so a second copy
# is acknowledged and ignored (SPEC §8.2 step 5, §8.3).
class LinkReceivedEvent < ApplicationRecord
  belongs_to :link_connection

  validates :event_id, :event_type, :received_via, :body, presence: true

  def document
    JSON.parse(body)
  end
end
