require "test_helper"

class DesktopWindowTest < ActiveSupport::TestCase
  test "the window test lets the same text fields through as the page" do
    css = Rails.root.join("app/assets/stylesheets/shell.css").read
    rules = css.scan(/^\.just-answered (:is\(.*) \{ pointer-events: auto !important; \}$/).flatten
    script = Rails.root.join("scripts/desktop-window.py").read
    list = script[/^TEXT_FIELD = \(\n(.*?)^\)$/m, 1].scan(/'([^'\n]*)'/).join

    assert_equal rules, [ list ], "TEXT_FIELD in scripts/desktop-window.py is not the list in shell.css"
    all = Rails.root.glob("app/assets/stylesheets/*.css").map(&:read).join
    # Every value but none lets presses through: auto, all, initial and so on.
    assert_equal 1, all.scan(/\.just-answered[^{}]*\{[^{}]*pointer-events:\s*(?!none\b)\w/).size, "another rule lets presses through"
  end
end
