# Links that hand a filled-in template to the person's own mail or messaging
# app. The app never sends anything itself.
module MessageTemplatesHelper
  # mailto:<address>?subject=...&body=... when the contact has a usable email.
  def template_mailto_url(rendered)
    email = rendered.email.to_s
    return unless email.match?(URI::MailTo::EMAIL_REGEXP)

    local, domain = email.split("@", 2)
    query = { "subject" => rendered.subject.presence, "body" => rendered.body }.compact
      .map { |key, value| "#{key}=#{ERB::Util.url_encode(value)}" }.join("&")
    "mailto:#{ERB::Util.url_encode(local)}@#{ERB::Util.url_encode(domain)}?#{query}"
  end

  # sms:<number>?body=... when the contact has a phone number.
  def template_sms_url(rendered)
    number = rendered.phone.to_s.gsub(/[^\d+]/, "")
    return if number.delete("+").empty?

    "sms:#{number}?body=#{ERB::Util.url_encode(rendered.body)}"
  end
end
