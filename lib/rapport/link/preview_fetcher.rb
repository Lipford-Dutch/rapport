module Rapport
  module Link
    # Previews as the caller (SPEC §7): only for links on an active
    # connection's peer origin, after the page has rendered, batched up to 25
    # refs, with a 3 s timeout, cached for cache_seconds (5 minutes by
    # default). When the peer cannot be reached the cached preview stays, with
    # its age; a failed attempt is not repeated for a minute.
    module PreviewFetcher
      BATCH = 25
      RETRY_AFTER_FAILURE = 60.seconds

      module_function

      def refresh(links, now: Time.current)
        Array(links).group_by(&:link_connection).each do |connection, group|
          next unless connection.active? && connection.granted_by_peer?("previews:read")

          due = group.reject { |link| link.preview_fresh?(now) || recently_attempted?(link, now) }
          due.each_slice(BATCH) { |batch| fetch(connection, batch, now) }
        end
        links
      end

      def recently_attempted?(link, now)
        link.preview_attempted_at.present? && link.preview_attempted_at > now - RETRY_AFTER_FAILURE
      end

      def fetch(connection, batch, now)
        body = { protocol: PROTOCOL, refs: batch.map { |link| { url: link.remote_url } } }
        response = connection.call_peer(:post, "/previews", body: body, timeout: PREVIEW_TIMEOUT)
        document = response.json
        unless response.status == 200 && document.is_a?(Hash) && Contract.valid?("previews-response", document) &&
            document["previews"].size == batch.size
          failed(connection, batch, now, response.error_code ? "#{connection.peer_name} answered #{response.error_code}." :
            "#{connection.peer_name} sent previews that do not match link/v1 (HTTP #{response.status}).")
          return
        end

        cache_seconds = document["cache_seconds"].to_i
        batch.each_with_index do |link, index|
          item = document["previews"][index]
          next unless item["ref"] == { "url" => link.remote_url }

          preview = item["preview"]
          if preview && !connection.peer_url?(preview["url"])
            next # SPEC §3.2: a preview whose URL has another origin is discarded.
          end
          link.store_preview!(preview, cache_seconds: cache_seconds, now: now)
        end
      rescue Client::Failure => e
        failed(connection, batch, now, e.message)
      end

      def failed(connection, batch, now, message)
        LinkedRecord.where(id: batch.map(&:id)).update_all(preview_attempted_at: now)
        batch.each { |link| link.preview_attempted_at = now }
        connection.record_error!(message)
      end
    end
  end
end
