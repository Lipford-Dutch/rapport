require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  test "the home page says the app is installed" do
    visit root_path
    assert_selector "h1", text: "rapport is installed"
  end
end
