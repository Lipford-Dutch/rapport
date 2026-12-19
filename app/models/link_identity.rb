# This install's Link v1 identity: an instance_id made once, kept in the
# database so it survives restores and domain changes, never derived from a
# hostname or a name (SPEC §4).
class LinkIdentity < ApplicationRecord
  validates :instance_id, presence: true, format: { with: /\Ainst_[0-9A-Za-z]{16,40}\z/ }

  def self.instance_id
    (first || create_first).instance_id
  end

  def self.create_first
    create!(instance_id: Rapport::Link::Tokens.instance_id)
  rescue ActiveRecord::RecordNotUnique
    first!
  end
  private_class_method :create_first
end
