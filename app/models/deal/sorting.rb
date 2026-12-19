# Allow-listed sort columns for the deal list.
module Deal::Sorting
  extend ActiveSupport::Concern

  SORT_COLUMNS = %w[name contact stage value owner status lost_reason expected_close_on closed_at updated_at last_activity_at created_at].freeze
  DEFAULT_SORT = "updated_at"

  included do
    scope :sorted_by, ->(column, direction = "desc") {
      col = sort_column(column)
      dir = sort_direction(direction).to_sym
      if (key = custom_sort_key(col))
        order_by_custom(key, dir)
      else
        case col
        when "contact"
          left_outer_joins(:contact).order(Contact.arel_table[:last_name].send(dir), Contact.arel_table[:first_name].send(dir), arel_table[:id].asc)
        when "stage"
          joins(:stage).order(Stage.arel_table[:position].send(dir), arel_table[:id].asc)
        when "owner"
          joins(:owner).order(User.arel_table[:name].send(dir), arel_table[:id].asc)
        when "expected_close_on"
          # A deal with no date comes last either way.
          order(arel_table[:expected_close_on].send(dir).nulls_last, arel_table[:id].asc)
        else
          order(arel_table[col].send(dir), arel_table[:id].asc)
        end
      end
    }
  end

  class_methods do
    def sort_column(column)
      col = column.to_s
      return col if SORT_COLUMNS.include?(col)
      return "custom:#{custom_sort_key(col)}" if custom_sort_key(col)

      DEFAULT_SORT
    end

    def sort_direction(direction)
      direction.to_s.downcase == "asc" ? "asc" : "desc"
    end
  end
end
