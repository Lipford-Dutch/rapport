require "test_helper"

class CustomFieldsHelperTest < ActionView::TestCase
  setup do
    @field = CustomField.create!(record_type: "Contact", key: "background", label: "Background", field_type: "textarea")
  end

  def shown(text)
    contact = contacts(:jordan)
    contact.update!(custom_fields: { background: text })
    Nokogiri::HTML5.fragment(format_custom_value(contact.reload, @field))
  end

  test "long text keeps its elements, links and words, and none of its classes" do
    html = shown(%(<div class="sidebar board-outcomes">One</div> <b CLASS='popover'>two</b> ) +
      %(<a href="https://example.com" title="Site" class="skip-link button">three</a>))

    assert_equal %w[custom-value__text], html.css("[class]").map { |element| element["class"] }
    assert_equal [ "One", "two", "three" ], [ html.at("div"), html.at("b"), html.at("a") ].map(&:text)
    assert_equal [ "https://example.com", "Site" ], html.at("a").then { |link| [ link["href"], link["title"] ] }
  end

  test "long text keeps its own paragraphs and line breaks" do
    html = shown("First line\nsecond line\n\nNew paragraph")
    assert_equal 2, html.css("span.custom-value__text").size
    assert_equal 1, html.css("br").size
  end
end
