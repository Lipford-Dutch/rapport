# The sections of Settings (docs/DESIGN.md, "Settings"). One list drives the
# hub page, the section list beside each settings page and the sidebar's
# Settings entry. A package that adds a settings page adds one entry here: its
# key, label, path helper, icon, one line of description, who may open it and
# the controllers that render it. Nothing else needs to change.
module SettingsHelper
  SettingsSection = Data.define(:key, :label, :route, :icon, :description, :owner_only, :controllers) do
    def visible_to?(user)
      !owner_only || user&.owner?
    end
  end

  SETTINGS_SECTIONS = [
    SettingsSection.new(key: :general, label: "General", route: :general_settings_path, icon: "settings",
      description: "The currency, and your business name and phone for templates.", owner_only: true, controllers: %w[general_settings]),
    SettingsSection.new(key: :users, label: "Users", route: :users_path, icon: "user",
      description: "Who can sign in, and who is an owner.", owner_only: true, controllers: %w[users]),
    SettingsSection.new(key: :custom_fields, label: "Custom fields", route: :custom_fields_path, icon: "type",
      description: "Fields of your own on contacts, companies and deals.", owner_only: true, controllers: %w[custom_fields]),
    SettingsSection.new(key: :pipelines, label: "Pipelines", route: :pipelines_path, icon: "square-kanban",
      description: "The stages a deal moves through.", owner_only: true, controllers: %w[pipelines stages]),
    SettingsSection.new(key: :packs, label: "Packs", route: :packs_path, icon: "package",
      description: "What is installed, and packs you can add.", owner_only: true, controllers: %w[packs]),
    SettingsSection.new(key: :api, label: "API & Agents", route: :api_tokens_path, icon: "bot",
      description: "Tokens for scripts and AI agents that work as you.", owner_only: false, controllers: %w[api_tokens]),
    SettingsSection.new(key: :webhooks, label: "Webhooks", route: :webhooks_path, icon: "link",
      description: "Send changes to other services, and take leads in from forms.", owner_only: true,
      controllers: %w[webhooks inbound_webhooks]),
    SettingsSection.new(key: :connected_apps, label: "Connected apps", route: :connected_apps_path, icon: "globe",
      description: "Pair with another app so records can link to each other.", owner_only: true, controllers: %w[connected_apps])
  ].freeze

  SETTINGS_CONTROLLERS = (SETTINGS_SECTIONS.flat_map(&:controllers) + %w[settings]).freeze

  # The sections the signed-in member may open, in order.
  def settings_sections
    SETTINGS_SECTIONS.select { |section| section.visible_to?(current_user) }
  end

  def settings_section_path(section)
    public_send(section.route)
  end

  # The section this page belongs to, if it is a settings page the member may open.
  def current_settings_section
    section = SETTINGS_SECTIONS.find { |candidate| candidate.controllers.include?(controller_name) }
    section if section&.visible_to?(current_user)
  end

  def settings_page?
    SETTINGS_CONTROLLERS.include?(controller_name)
  end

  # A settings page's breadcrumb starts at Settings; others keep their own.
  def settings_breadcrumb(breadcrumb)
    return breadcrumb unless current_settings_section

    settings = link_to("Settings", settings_path)
    breadcrumb.present? ? safe_join([ settings, " / ", breadcrumb ]) : settings
  end
end
