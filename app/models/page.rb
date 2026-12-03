# Hand-written offset pagination shared across record index pages.
class Page
  DEFAULT_PER_PAGE = 50

  attr_reader :records, :number, :per_page, :total_count

  def self.paginate(scope, page:, per_page: DEFAULT_PER_PAGE)
    total = scope.count
    total_pages = [ (total.to_f / per_page).ceil, 1 ].max
    number = page.to_i
    number = 1 if number < 1
    number = total_pages if number > total_pages
    offset = (number - 1) * per_page

    new(
      records: scope.limit(per_page).offset(offset),
      number: number,
      per_page: per_page,
      total_count: total
    )
  end

  def initialize(records:, number:, per_page:, total_count:)
    @records = records
    @number = number
    @per_page = per_page
    @total_count = total_count
  end

  def total_pages
    [ (total_count.to_f / per_page).ceil, 1 ].max
  end

  def prev_page
    number > 1 ? number - 1 : nil
  end

  def next_page
    number < total_pages ? number + 1 : nil
  end

  def multiple_pages?
    total_pages > 1
  end

  def from
    total_count.zero? ? 0 : ((number - 1) * per_page) + 1
  end

  def to
    [ number * per_page, total_count ].min
  end
end
