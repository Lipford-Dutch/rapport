require "test_helper"

# docs/DESIGN.md §7: every color comes from tokens.css.
class StylesheetsTest < ActiveSupport::TestCase
  test "no stylesheet but tokens.css holds a hex color" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      next if path.basename.to_s == "tokens.css"
      assert_no_match(/#\h{3,8}\b/, path.read, "#{path.basename} has a hex color")
    end
  end
end
