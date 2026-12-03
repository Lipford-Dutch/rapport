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
end
