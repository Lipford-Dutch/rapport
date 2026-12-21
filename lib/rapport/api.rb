module Rapport
  module Api
    EVENTS_EPOCH_KEY = "events_epoch"
    DEFAULT_EVENTS_EPOCH = "1"
    MAX_BODY_BYTES = 1.megabyte

    module_function

    # Monotonic or unique token stored in workspace_settings under "events_epoch".
    # Rotated on database restore so event pollers can detect rewound event IDs.
    def events_epoch
      WorkspaceSetting.get(EVENTS_EPOCH_KEY, DEFAULT_EVENTS_EPOCH)
    end
  end
end
