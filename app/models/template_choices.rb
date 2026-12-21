# The message templates the activity composer offers for a record. On a deal,
# a template that a pack ships for its own pipeline is left out when the deal
# is in another pipeline; templates made in the app, and those of a pack that
# ships no pipeline, are always offered.
class TemplateChoices
  # The picker gets a search box above this many templates.
  SEARCH_FROM = 8

  def self.for(subject)
    templates = MessageTemplate.active.ordered.to_a
    return templates unless subject.is_a?(Deal)

    pipeline_packs = Pipeline.where.not(pack_name: nil).distinct.pluck(:pack_name)
    own_pack = subject.pipeline&.pack_name
    templates.reject { |template| template.pack_name.in?(pipeline_packs) && template.pack_name != own_pack }
  end
end
