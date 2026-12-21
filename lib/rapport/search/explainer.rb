module Rapport
  module Search
    # Builds the human-readable summary and optional "Matched in" explanation for
    # a search hit, without ever exposing raw index text or external IDs.
    module Explainer
      EXCERPT_RADIUS = 45
      EXCERPT_MAX = 120

      Explanation = Data.define(:summary, :matched_field, :matched_value, :snippet)

      module_function

      def explain(record, query_text, raw_snippet: "")
        tokens, phone_digits = parse_query(query_text)

        case record
        when Activity
          Explanation.new(summary: raw_snippet.to_s, matched_field: nil, matched_value: nil, snippet: raw_snippet.to_s)
        else
          explain_entity(record, tokens, phone_digits)
        end
      end

      def parse_query(query_text)
        normalized = query_text.to_s.unicode_normalize(:nfkc)
        tokens = normalized.scan(/[\p{L}\p{N}]+/)
          .map { |t| t[0, MAX_TOKEN_LENGTH].downcase }
          .first(MAX_TOKENS)
        [ tokens, Search.phone_query_digits(normalized) ]
      end

      def explain_entity(record, tokens, phone_digits)
        items = summary_items(record)
        marked_items = items.map { |item| highlight_item(item[:text], tokens, phone_digits, phone: item[:phone]) }
        summary = marked_items.join(" · ")

        matched_field, matched_value = find_matched_in(record, items, tokens, phone_digits)
        snippet =
          if matched_field
            [ summary, "#{matched_field}: #{matched_value}" ].reject(&:empty?).join(" — ")
          else
            summary
          end

        Explanation.new(
          summary: summary,
          matched_field: matched_field,
          matched_value: matched_value,
          snippet: snippet
        )
      end

      def summary_items(record)
        case record
        when Contact
          items = []
          items << { text: record.company.name, phone: false } if record.company&.name.present?
          items << { text: record.email, phone: false } if record.email.present?
          items << { text: record.phone, phone: true } if record.phone.present?
          items
        when Company
          items = []
          items << { text: display_website(record.website), phone: false } if record.website.present?
          items << { text: record.phone, phone: true } if record.phone.present?
          items
        when Deal
          items = []
          items << { text: record.contact.full_name, phone: false } if record.contact&.full_name.present?
          stage_label = deal_stage_label(record)
          items << { text: stage_label, phone: false } if stage_label.present?
          items << { text: Rapport::Money.format(record.value || 0), phone: false }
          items
        when Task
          [ record.subject&.search_title, "Due #{record.due_on.iso8601}", ("Done" if record.done?) ]
            .compact_blank
            .map { |text| { text: text, phone: false } }
        else
          []
        end
      end

      def display_website(url)
        url.to_s.sub(%r{\Ahttps?://}i, "").delete_suffix("/")
      end

      def deal_stage_label(deal)
        return "Won" if deal.won?
        return "Lost" if deal.lost?

        deal.stage&.name
      end

      def find_matched_in(record, items, tokens, phone_digits)
        visible_texts = [ record.search_title.to_s ] + items.map { |i| i[:text].to_s }
        visible_phones = items.select { |i| i[:phone] }.map { |i| i[:text].to_s }

        uncovered_tokens = tokens.reject { |t| visible_texts.any? { |txt| token_match?(txt, t, prefix: t == tokens.last) } }
        phone_uncovered = phone_digits.any? && visible_phones.none? { |p| phone_match?(p, phone_digits) }
        return [ nil, nil ] if uncovered_tokens.empty? && !phone_uncovered

        best = nil
        best_score = 0
        extra_candidates(record).each do |label, value, is_phone|
          next if value.blank?

          score = uncovered_tokens.count { |t| token_match?(value, t, prefix: t == tokens.last) }
          score += 2 if phone_uncovered && is_phone && phone_match?(value, phone_digits)
          next unless score > best_score

          best_score = score
          best = [ label, value, is_phone ]
        end
        return [ nil, nil ] unless best

        label, value, is_phone = best
        excerpt = excerpt_around(value, tokens, phone_digits, phone: is_phone)
        [ label, highlight_item(excerpt, tokens, phone_digits, phone: is_phone) ]
      end

      def extra_candidates(record)
        list = []
        case record
        when Contact
          list << [ "Title", record.title, false ] if record.title.present?
          append_custom_and_tags(list, record)
          list << [ "Notes", record.notes, true ] if record.notes.present?
        when Company
          list << [ "Address", record.address, false ] if record.address.present?
          append_custom_and_tags(list, record)
          list << [ "Notes", record.notes, true ] if record.notes.present?
        when Deal
          list << [ "Company", record.company.name, false ] if record.company&.name.present?
          list << [ "Lost reason", record.lost_reason, false ] if record.lost_reason.present?
          append_custom_and_tags(list, record)
        when Task
          list << [ "Notes", record.notes, false ] if record.notes.present?
        end
        list
      end

      def append_custom_and_tags(list, record)
        if record.respond_to?(:custom_values_hash)
          record.custom_values_hash.each do |key, raw|
            next if raw.blank?

            field = CustomField.find_cached(record.class.name, key)
            label = field&.label || key.to_s.humanize
            text = raw.is_a?(Array) ? raw.join(", ") : raw.to_s
            list << [ label, text, field&.field_type == "phone" ]
          end
        end

        if record.respond_to?(:tag_names)
          record.tag_names.each { |tag| list << [ "Tag", tag, false ] }
        end
      end

      def token_regex(token, prefix: false)
        escaped = Regexp.escape(token)
        prefix ? /(?<![\p{L}\p{N}])#{escaped}/i : /(?<![\p{L}\p{N}])#{escaped}(?![\p{L}\p{N}])/i
      end

      def token_match?(text, token, prefix: false)
        text.to_s.unicode_normalize(:nfkc).match?(token_regex(token, prefix: prefix))
      end

      def phone_match?(text, phone_digits)
        return false if phone_digits.empty?

        digits = text.to_s.unicode_normalize(:nfkc).gsub(/[^0-9]/, "")
        return false if digits.length < MIN_PHONE_DIGITS

        phone_digits.any? { |q| digits.include?(q) }
      end

      def highlight_item(text, tokens, phone_digits, phone: false)
        str = text.to_s
        return str if str.empty?

        if phone && phone_digits.any? && phone_match?(str, phone_digits)
          # Highlight the matching phone number run in place (handles notes with merged phones too).
          highlighted = str.gsub(/[\d()+.\-\/\s]{#{MIN_PHONE_DIGITS},}/) do |chunk|
            phone_match?(chunk, phone_digits) ? "#{MARK_START}#{chunk.strip}#{MARK_END}" : chunk
          end
          return highlighted if highlighted.include?(MARK_START)
        end

        return str if tokens.empty?

        patterns = tokens.uniq.map { |t| token_regex(t, prefix: t == tokens.last) }
        combined = Regexp.union(patterns)
        str.gsub(combined) { |m| "#{MARK_START}#{m}#{MARK_END}" }
      end

      def excerpt_around(text, tokens, phone_digits, phone: false)
        clean = text.to_s.squish
        return clean if clean.length <= EXCERPT_MAX

        pos = first_match_index(clean, tokens, phone_digits, phone: phone) || 0
        start_idx = [ pos - EXCERPT_RADIUS, 0 ].max
        start_idx = clean.index(/\s/, start_idx)&.+(1) || start_idx if start_idx > 0
        end_idx = [ start_idx + EXCERPT_MAX, clean.length ].min
        end_idx = clean.rindex(/\s/, end_idx) || end_idx if end_idx < clean.length && end_idx > start_idx + 20

        prefix = start_idx > 0 ? "…" : ""
        suffix = end_idx < clean.length ? "…" : ""
        "#{prefix}#{clean[start_idx...end_idx].strip}#{suffix}"
      end

      def first_match_index(text, tokens, phone_digits, phone: false)
        if phone && phone_digits.any?
          text.enum_for(:scan, /[\d()+.\-\/\s]{#{MIN_PHONE_DIGITS},}/).each do |chunk|
            return Regexp.last_match.begin(0) if phone_match?(chunk, phone_digits)
          end
        end

        tokens.filter_map { |t| text.index(token_regex(t, prefix: t == tokens.last)) }.min
      end
    end
  end
end
