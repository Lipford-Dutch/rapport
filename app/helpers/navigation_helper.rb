module NavigationHelper
  NavItem = Data.define(:key, :label, :path, :icon, :count, :shortcut, :controllers)

  # Single source of truth for sidebar navigation. Later milestones add items here.
  def primary_navigation_items
    [
      NavItem.new(
        key: :contacts,
        label: "Contacts",
        path: contacts_path,
        icon: "users",
        count: Contact.active.count,
        shortcut: "g c",
        controllers: %w[contacts]
      ),
      NavItem.new(
        key: :companies,
        label: "Companies",
        path: companies_path,
        icon: "building-2",
        count: Company.active.count,
        shortcut: "g o",
        controllers: %w[companies]
      )
    ]
  end

  def nav_item_current?(item)
    item.controllers.include?(controller_name)
  end

  def keyboard_shortcut_routes(create_path: nil)
    routes = {}
    primary_navigation_items.each do |item|
      routes[item.shortcut] = item.path if item.shortcut.present?
    end
    routes["c"] = create_path if create_path.present?
    routes
  end
end
