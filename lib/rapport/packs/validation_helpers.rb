module Rapport
  module Packs
    module ValidationHelpers
      private
        def add_error(file, path, message)
          prefix = path.present? ? "#{file}: #{path}" : file
          @errors << "#{prefix}: #{message}"
        end

        def check_unknown_keys(file, path, hash, allowed)
          (hash.keys.map(&:to_s) - allowed).each do |extra|
            key_path = path.present? ? "#{path}.#{extra}" : extra
            add_error(file, key_path, "unknown key")
          end
        end

        def check_length(file, path, value, max: ApplicationRecord::SHORT_TEXT_MAX)
          return unless value.is_a?(String) && value.length > max

          add_error(file, path, "is too long (maximum is #{max} characters)")
        end
    end
  end
end
