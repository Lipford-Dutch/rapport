module Rapport
  module Packs
    # Small RFC 4180 CSV reader so sample loading needs no extra gem beyond Gemfile.
    module CsvReader
      class MalformedError < StandardError; end

      def self.parse(content)
        rows = []
        row = []
        field = +""
        in_quotes = false
        i = 0
        len = content.length

        while i < len
          ch = content[i]
          if in_quotes
            if ch == '"'
              if content[i + 1] == '"'
                field << '"'
                i += 2
              else
                in_quotes = false
                i += 1
              end
            else
              field << ch
              i += 1
            end
          elsif ch == '"' && field.empty?
            in_quotes = true
            i += 1
          elsif ch == ","
            row << field
            field = +""
            i += 1
          elsif ch == "\r" || ch == "\n"
            i += 1 if ch == "\r" && content[i + 1] == "\n"
            row << field
            rows << row unless row == [ "" ]
            row = []
            field = +""
            i += 1
          else
            field << ch
            i += 1
          end
        end

        raise MalformedError, "unclosed quote" if in_quotes

        if !field.empty? || !row.empty?
          row << field
          rows << row
        end

        return [ [], [] ] if rows.empty?

        headers = rows.shift.map { |h| h.to_s.strip }
        records = rows.map do |r|
          headers.each_with_index.each_with_object({}) do |(h, idx), hash|
            hash[h] = r[idx]
          end
        end
        [ headers, records ]
      end
    end
  end
end
