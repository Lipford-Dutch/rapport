# Renders a Lucide icon from app/assets/images/icons inline, so it takes
# currentColor and the .icon size classes. Decorative by default; pass label:
# for an icon that stands alone and needs an accessible name.
module IconsHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")
  ICON_NAME = /\A[a-z0-9]+(-[a-z0-9]+)*\z/

  def icon(name, label: nil, size: nil, **options)
    svg = IconsHelper.svg_source(name.to_s)
    classes = [ "icon", ("icon--#{size}" if size), options.delete(:class) ].compact.join(" ")
    attrs = { class: classes, focusable: "false" }
    attrs.merge!(label ? { role: "img", "aria-label": label } : { "aria-hidden": "true" })
    attrs.merge!(options)

    svg.sub("<svg ", "<svg #{tag.attributes(attrs)} ")
       .sub(/ width="24" height="24"/, "")
       .html_safe # our own committed SVG files, never user input
  end

  def self.svg_source(name)
    @svg_sources ||= {}
    @svg_sources[name] ||= begin
      path = ICON_DIR.join("#{name}.svg")
      raise ArgumentError, "unknown icon: #{name.inspect}" unless name.match?(ICON_NAME) && path.file?
      path.read.strip
    end
  end
end
