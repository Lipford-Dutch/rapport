require "test_helper"

# docs/DESIGN.md §1, §4, §7: every color comes from tokens.css, no font size under 13px, no transition: all.
class StylesheetsTest < ActiveSupport::TestCase
  test "no stylesheet but tokens.css holds a hex color" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      next if path.basename.to_s == "tokens.css"
      assert_no_match(/#\h{3,8}\b/, path.read, "#{path.basename} has a hex color")
    end
  end

  test "no stylesheet uses transition: all" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      assert_no_match(/transition\s*:\s*all\b/i, path.read, "#{path.basename} uses transition: all")
    end
  end

  test "no stylesheet declares a font size under 13px" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      path.read.scan(/font(?:-size)?\s*:[^;]*?\b(\d+(?:\.\d+)?)px\b/i) do |match|
        size = match.first.to_f
        assert_operator size, :>=, 13.0, "#{path.basename} declares a font size under 13px (#{size}px)"
      end
    end
  end

  # A class counts as used when a view, helper, controller or script names it,
  # or builds it from its block, as in "avatar--#{size}".
  test "every class a stylesheet names is used" do
    sources = Rails.root.glob("app/{controllers,helpers,javascript,models,views}/**/*.{rb,erb,js}").map(&:read).join("\n")
    words = sources.scan(/[\w-]+/).to_set
    built = sources.scan(/([\w-]+--)\#\{/).flatten.to_set

    unused = Rails.root.glob("app/assets/stylesheets/**/*.css").flat_map do |path|
      css = path.read.gsub(%r{/\*.*?\*/}m, "")
      names = css.scan(/\.([a-z][\w-]*)(?=[^{};]*\{)/).flatten.uniq
      names.reject { |name| words.include?(name) || built.include?(name[/\A.+--/]) }.map { |name| "#{path.basename}: .#{name}" }
    end
    assert_empty unused, "no page can show these; delete the rules"
  end
end
