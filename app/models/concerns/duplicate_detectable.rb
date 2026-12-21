# What makes two records look like the same one. A contact is recognised by its
# email; a company by its website's domain, or by its name. The same keys find
# likely duplicates when a record is added by hand and match rows on import.
module DuplicateDetectable
  extend ActiveSupport::Concern

  # Sites where each page is a different business, so sharing one says nothing.
  SHARED_HOSTS = %w[
    facebook.com fb.com instagram.com linkedin.com x.com twitter.com youtube.com tiktok.com
    yelp.com etsy.com linktr.ee google.com sites.google.com business.site maps.google.com
    maps.app.goo.gl g.page github.com medium.com nextdoor.com angi.com houzz.com
  ].freeze
  WARNING_LIMIT = 3
  MIN_PHONE_DIGITS = 7
  NATIONAL_PHONE_DIGITS = 10
  STRIPPED_PHONE_SQL = "REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(" \
                       "COALESCE(phone, ''), ' ', ''), '-', ''), '(', ''), ')', ''), '+', ''), '.', ''), '/', '')".freeze
  PHONE_KEY_SQL = "CASE WHEN LENGTH(#{STRIPPED_PHONE_SQL}) > #{NATIONAL_PHONE_DIGITS} " \
                  "THEN SUBSTR(#{STRIPPED_PHONE_SQL}, -#{NATIONAL_PHONE_DIGITS}) " \
                  "ELSE #{STRIPPED_PHONE_SQL} END".freeze
  COMPANY_SUFFIXES = %w[
    inc incorporated llc ltd limited corp corporation co company
    lp llp pllc pc plc gmbh sa sarl bv pty ag
  ].freeze

  class_methods do
    def email_key(email)
      email.to_s.strip.downcase.presence
    end

    # Seven or more digits, taking the last ten when a country code is present.
    def phone_key(phone)
      digits = phone.to_s.unicode_normalize(:nfkc).gsub(/[^0-9]/, "")
      return nil if digits.length < MIN_PHONE_DIGITS

      digits.length > NATIONAL_PHONE_DIGITS ? digits[-NATIONAL_PHONE_DIGITS..] : digits
    end

    def ids_matching_phone_key(key)
      return [] if key.blank?

      where.not(phone: [ nil, "" ])
        .where("#{PHONE_KEY_SQL} = ?", key)
        .pluck(:id, :phone)
        .filter_map { |id, phone| id if phone_key(phone) == key }
    end

    # "https://www.Example.com:443/about" and "example.com" are both example.com.
    # Nil for a blank, an unreadable address or a site businesses share.
    def website_key(website)
      text = website.to_s.strip
      return nil if text.empty?

      text = "https://#{text}" unless text.match?(%r{\A[a-z][a-z0-9+.-]*://}i)
      host = URI.parse(text).host.to_s.downcase.delete_suffix(".").sub(/\A(?:www|m)\./, "")
      host if host.include?(".") && SHARED_HOSTS.exclude?(host)
    rescue URI::InvalidURIError
      nil
    end

    # A name compared without its case or extra spaces (used by CSV import).
    def name_key(name)
      name.to_s.unicode_normalize(:nfc).squish.downcase.presence
    end

    # A company name compared without case, punctuation or legal suffixes.
    def company_duplicate_name_key(name)
      words = name.to_s.unicode_normalize(:nfkc).downcase.gsub(/[.''’]/, "").gsub(/[^\p{L}\p{N}]+/, " ").split
      return nil if words.empty?

      trimmed = words.dup
      trimmed.pop while trimmed.size > 1 && COMPANY_SUFFIXES.include?(trimmed.last)
      trimmed.join(" ").presence
    end
  end

  # Up to WARNING_LIMIT saved records that look like this one, active ones first.
  def possible_duplicates
    likely_duplicates.where.not(id: id).order(Arel.sql("archived_at IS NOT NULL"), :id).first(WARNING_LIMIT)
  end
end
