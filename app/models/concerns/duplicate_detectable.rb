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

  class_methods do
    def email_key(email)
      email.to_s.strip.downcase.presence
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

    # A name compared without its case or extra spaces.
    def name_key(name)
      name.to_s.unicode_normalize(:nfc).squish.downcase.presence
    end
  end

  # Up to WARNING_LIMIT saved records that look like this one, active ones first.
  def possible_duplicates
    likely_duplicates.where.not(id: id).order(Arel.sql("archived_at IS NOT NULL"), :id).first(WARNING_LIMIT)
  end
end
