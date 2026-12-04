# Allow-listed sort columns for the deal list.
module Deal::Sorting
  extend ActiveSupport::Concern

  SORT_COLUMNS = %w[name contact stage value owner closed_at updated_at].freeze
  DEFAULT_SORT = "updated_at"

  included do
    scope :sorted_by, ->(column, direction = "desc") {
      col = sort_column(column)
      dir = sort_direction(direction).to_sym
      case col
      when "contact"
        joins(:contact).order(Contact.arel_table[:last_name].send(dir), Contact.arel_table[:first_name].send(dir), arel_table[:id].asc)
      when "stage"
        joins(:stage).order(Stage.arel_table[:position].send(dir), arel_table[:id].asc)
      when "owner"
        joins(:owner).order(User.arel_table[:name].send(dir), arel_table[:id].asc)
      else
        order(arel_table[col].send(dir), arel_table[:id].asc)
      end
    }
  end

  class_methods do
    def sort_column(column)
      SORT_COLUMNS.include?(column.to_s) ? column.to_s : DEFAULT_SORT
    end

    def sort_direction(direction)
      direction.to_s.downcase == "asc" ? "asc" : "desc"
    end
  end
end
