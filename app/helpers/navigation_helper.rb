module NavigationHelper
  NavItem = Data.define(:key, :label, :path, :icon, :count, :shortcut, :controllers)

  # Single source of truth for sidebar navigation. Later milestones add items here.
  def primary_navigation_items
    @primary_navigation_items ||= begin
      mine = Today.new(member: current_user)
      [
      NavItem.new(
        key: :attention,
        label: "Today",
        path: needs_attention_path,
        icon: "circle-alert",
        count: mine.attention_count,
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
        count: mine.open_task_count,
        shortcut: "g t",
        controllers: %w[tasks]
      )
      ]
    end
  end

  # A sidebar item's count; the id lets a Turbo Stream keep it true.
  def nav_count(item)
    alarm = item.key == :attention && item.count.positive?
    tag.span(item.count, id: "nav_count_#{item.key}", class: "nav__count#{' nav__count--attention' if alarm}")
  end

  def nav_item_current?(item)
    item.controllers.include?(controller_name)
  end

  # Saved views by record type (contacts, companies, deals), then position.
  # On a deals list or board for one pipeline, deal views of another pack's pipeline are left out.
  def sidebar_saved_views
    order = SavedView::RECORD_TYPES
    views = Current.saved_views
    views = (@pipeline_views ||= Rapport::Views::PipelineViews.new(@pipeline)).offer(views) if @pipeline && controller_name.in?(%w[deals deal_board])
    views.sort_by.with_index { |v, i| [ order.index(v.record_type) || order.size, i ] }
  end

  def sidebar_saved_view_current?(view)
    params[:saved_view] == view.key && controller_name == view.record_type.tableize
  end

  def current_installed_pack
    return @current_installed_pack if defined?(@current_installed_pack)

    @current_installed_pack = InstalledPack.latest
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
