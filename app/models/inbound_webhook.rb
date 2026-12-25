# Inbound lead capture webhook managed by workspace owners under /inbound_webhooks.
# Accepts POST /hooks/in/:token with generic JSON or form-encoded payloads to
# upsert a contact (and optional company, deal, and activity).
class InboundWebhook < ApplicationRecord
  TOKEN_PREFIX = "inb_"
  # "When the contact already exists": the choices and their one-line help.
  EXISTING_CONTACT_CHOICES = {
    "blanks" => [ "Fill blank fields only", "Empty fields are filled and new tags added; nothing already on the contact is replaced." ],
    "never" => [ "Leave the contact as it is", "Nothing on the contact changes." ],
    "overwrite" => [ "Replace with what was sent", "Every field sent replaces the one on the contact, notes included." ]
  }.freeze

  belongs_to :default_owner, class_name: "User", optional: true
  belongs_to :default_pipeline, class_name: "Pipeline", optional: true
  belongs_to :default_stage, class_name: "Stage", optional: true
  # The deals its leads opened. They outlive it: the database clears the reference.
  has_many :deals

  attr_reader :revealed_token, :revealed_signing_secret

  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :signing_secret, with: ->(v) { v.to_s.strip.presence }

  before_validation :assign_token, on: :create
  before_validation :normalize_default_tags

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates :token, presence: true, uniqueness: true
  validates :on_existing_contact, inclusion: { in: Rapport::Webhooks::LeadMerge::POLICIES }
  validate :stage_matches_pipeline

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(created_at: :desc, id: :desc) }

  def enable_signing_secret!
    self.signing_secret = Rapport::Webhooks::Signer.generate_secret
    @revealed_signing_secret = signing_secret
  end

  def record_receipt!
    self.class.where(id: id).update_all([ "received_count = received_count + 1, last_received_at = ?", Time.current ])
  end

  def resolved_owner
    return default_owner if default_owner&.active?

    User.active.where(role: "owner").order(:id).first || User.active.order(:id).first
  end

  # Who owns a contact or company a lead creates: the default owner when one
  # is chosen and still active, else nobody.
  def lead_owner
    default_owner if default_owner&.active?
  end

  def resolved_pipeline
    return default_pipeline if default_pipeline && !default_pipeline.archived?

    Pipeline.current
  end

  def resolved_stage(pipeline = resolved_pipeline)
    return nil unless pipeline
    return default_stage if default_stage && default_stage.pipeline_id == pipeline.id

    pipeline.stages.where(hidden: false).order(:position, :id).first || pipeline.stages.order(:position, :id).first
  end

  private
    def assign_token
      return if token.present?

      self.token = "#{TOKEN_PREFIX}#{SecureRandom.hex(20)}"
      @revealed_token = token
    end

    def normalize_default_tags
      raw = default_tags
      list = case raw
      when String then raw.split(",")
      when Array then raw
      else []
      end
      self.default_tags = list.map { |t| t.to_s.strip.downcase }.reject(&:empty?).uniq
    end

    def stage_matches_pipeline
      return if default_stage.nil? || default_pipeline.nil?
      return if default_stage.pipeline_id == default_pipeline.id

      errors.add(:default_stage, "must belong to the selected pipeline")
    end
end
