class MessageTemplate < ApplicationRecord
  include Archivable

  KINDS = %w[email message call note].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/

  # The activity kind a template is logged as when inserted into the composer.
  ACTIVITY_KINDS = { "email" => "message", "message" => "message", "call" => "call", "note" => "note" }.freeze

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :kind, with: ->(v) { v.to_s.strip.downcase }
  normalizes :subject, with: ->(v) { v.to_s.strip.presence }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }

  before_validation :assign_key, on: :create

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :subject, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :pack_name, maximum: SHORT_TEXT_MAX
  validates :kind, inclusion: { in: KINDS }
  validates :body, presence: true
  validates_length_when_changed :body, maximum: LONG_TEXT_MAX

  scope :ordered, -> { order(:kind, :name, :id) }

  def from_pack?
    pack_name.present?
  end

  def activity_kind
    ACTIVITY_KINDS.fetch(kind, "message")
  end

  # The subject and body with merge variables filled for a contact, company
  # or deal, as plain text, and what was left unfilled (see
  # Rapport::Templates::Renderer).
  def render_for(record, user: Current.user)
    context = Rapport::Templates::Renderer.context_for(record, user: user)
    renderer = Rapport::Templates::Renderer.new(context)
    Rapport::Templates::Renderer::Result.new(
      subject: subject.present? ? renderer.render(subject) : nil,
      body: renderer.render(body),
      contact: context.contact,
      unfilled: renderer.unfilled
    )
  end

  private
    # A template made in the app gets a stable key from its name.
    def assign_key
      return if key.present?

      base = name.to_s.parameterize(separator: "_").first(SHORT_TEXT_MAX - 10)
      base = "template_#{base}" unless base.match?(/\A[a-z]/)
      base = base.delete_suffix("_")
      candidate = base
      suffix = 1
      while self.class.exists?(key: candidate)
        suffix += 1
        candidate = "#{base}_#{suffix}"
      end
      self.key = candidate
    end
end
