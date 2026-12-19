module LinksHelper
  SCOPE_TEXT = {
    "previews:read" => "see previews", "events:read" => "read updates", "events:write" => "send updates",
    "projects:write" => "start projects"
  }.freeze

  # A connected app's record address, only when it is plain http(s).
  def external_record_url(url)
    uri = URI.parse(url.to_s)
    uri.is_a?(URI::HTTP) && uri.host.present? ? uri.to_s : nil
  rescue URI::Error
    nil
  end

  def link_scopes_text(scopes)
    list = Array(scopes)
    return "nothing" if list.empty?

    list.map { |scope| SCOPE_TEXT[scope] || scope }.to_sentence
  end

  def link_connection_status(connection)
    case connection.status
    when "active" then tag.span("Active", class: "chip")
    when "paused"
      reason = { "restore" => "after a restore", "owner" => "by you", "delivery_failures" => "after failed deliveries" }[connection.status_reason]
      tag.span("Paused #{reason}".strip, class: "chip chip--attention")
    else
      tag.span(connection.status_reason == "peer_revoked" ? "Disconnected by the other app" : "Disconnected", class: "chip chip--lost")
    end
  end

  # "12 of 18 done · as of 3 min ago" (SPEC §7: show the age of cached data).
  def linked_record_age(link)
    return nil unless link.preview_fetched_at

    "as of #{time_ago_in_words(link.preview_fetched_at)} ago"
  end
end
