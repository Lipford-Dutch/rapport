module LinkApi
  # POST /api/link/v1/pair (SPEC §5.2, §5.3): no bearer token, only the
  # one-use code. At most 10 attempts a minute from one client address; every
  # code failure answers the same 400 pairing_code_invalid.
  class PairingsController < BaseController
    # A rate limit on a cache that keeps nothing (the test environment's)
    # would never limit, so that case gets its own memory store.
    RATE_STORE = Rails.cache.is_a?(ActiveSupport::Cache::NullStore) ? ActiveSupport::Cache::MemoryStore.new : Rails.cache

    skip_before_action :authenticate_link_connection!
    rate_limit to: 10, within: 1.minute, store: RATE_STORE, name: "link_pair",
      with: -> { render_link_error(Rapport::Link::Error.new("rate_limited", "Too many pairing attempts; wait a minute.", retry_after: 60)) }

    def create
      render_document Rapport::Link::Pairing.accept!(body_document), status: :created
    end
  end
end
