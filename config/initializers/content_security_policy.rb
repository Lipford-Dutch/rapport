# Everything rapport serves comes from its own origin: no CDN, no inline style
# attributes, and only the inline scripts Rails marks with this response's nonce
# (the import map, its loader and the theme script in the layouts' <head>).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.base_uri        :none
    policy.connect_src     :self
    policy.font_src        :self
    policy.form_action     :self
    policy.frame_ancestors :none
    # blob: is the preview of a photo or logo chosen but not yet uploaded.
    policy.img_src         :self, :data, :blob
    policy.object_src      :none
    policy.script_src      :self
    policy.style_src       :self
  end

  # Turbo reads the nonce from csp_meta_tag for its progress bar's <style>.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
