module NavigationHelper
  NavItem = Data.define(:key, :label, :path, :icon, :count, :shortcut, :controllers)

  # Single source of truth for sidebar navigation. Later milestones add items here.
  def primary_navigation_items
    @primary_navigation_items ||= [
      NavItem.new(
        key: :attention,
        label: "Needs attention",
        path: needs_attention_path,
        icon: "circle-alert",
        count: Task.needs_attention(Date.current).count + Deal.without_next_task.count,
        shortcut: "g a",
        controllers: %w[needs_attention]
      ),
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
      ),
      NavItem.new(
        key: :deals,
        label: "Deals",
        path: deals_path,
        icon: "handshake",
        count: Deal.active.open.count,
        shortcut: "g d",
        controllers: %w[deals deal_board deal_progress]
      ),
      NavItem.new(
        key: :tasks,
        label: "Tasks",
        path: tasks_path,
        icon: "list-checks",
        count: Task.open.count,
        shortcut: "g t",
        controllers: %w[tasks]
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
