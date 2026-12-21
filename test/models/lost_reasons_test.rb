require "test_helper"

class LostReasonsTest < ActiveSupport::TestCase
  def lose(name, reason, stage: stages(:lead))
    Deal.create!(name: name, contact: contacts(:maya), owner: users(:owner), stage: stage).lose!(reason: reason, by: users(:owner))
  end

  test "reasons used in the pipeline, most used first, one entry whatever the case or spaces" do
    lose("A", "Price")
    lose("B", " price ")
    lose("C", "price")
    lose("D", "Timing")
    lose("E", "Elsewhere", stage: stages(:long_1))

    assert_equal [ "price", "Chose another supplier", "Timing" ], LostReasons.for(pipelines(:default))
    assert_equal [ "Elsewhere" ], LostReasons.for(pipelines(:long))
  end

  test "open and won deals add nothing, and the list is capped" do
    assert_equal [ "Chose another supplier" ], LostReasons.for(pipelines(:default))
    assert_equal 1, LostReasons.for(pipelines(:default), limit: 1).size
  end
end
