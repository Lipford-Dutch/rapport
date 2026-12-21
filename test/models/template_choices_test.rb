require "test_helper"

class TemplateChoicesTest < ActiveSupport::TestCase
  setup do
    pipelines(:long).update!(pack_name: "trade")
    @trade = MessageTemplate.create!(name: "After the handover", kind: "message", body: "Hi", pack_name: "trade")
    @own = MessageTemplate.create!(name: "Written here", kind: "note", body: "Hi")
  end

  test "a deal is not offered templates a pack ships for another pipeline" do
    names = TemplateChoices.for(deals(:renewal)).map(&:name)
    assert_includes names, "Written here"
    assert_includes names, "Introduction email", "a pack that ships no pipeline is offered everywhere"
    assert_not_includes names, "After the handover"

    assert_includes TemplateChoices.for(deals(:long_deal)).map(&:name), "After the handover"
  end

  test "contacts and companies are offered every active template" do
    assert_includes TemplateChoices.for(contacts(:maya)), @trade
    @trade.archive!
    assert_not_includes TemplateChoices.for(contacts(:maya)), @trade
  end
end
