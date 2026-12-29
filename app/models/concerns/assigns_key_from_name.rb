module AssignsKeyFromName
  private
    def assign_key(prefix)
      return if key.present?

      base = name.to_s.parameterize(separator: "_").first(ApplicationRecord::SHORT_TEXT_MAX - 10)
      base = "#{prefix}_#{base}" unless base.match?(/\A[a-z]/)
      base = base.delete_suffix("_")
      candidate = base
      suffix = 1
      while self.class.exists?(key: candidate)
        suffix += 1
        candidate = "#{base}_#{suffix}"
      end
      self.key = candidate
    end
end
