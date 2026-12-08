# The Content-Security-Policy for Cairn's pages (M6). Everything comes from Cairn
# itself: no page loads an image, script, style, font or frame from another
# site, so formatted text cannot make a reader's browser call out.
# - img-src allows data: and blob:, which the editor (Lexxy) uses to preview a
#   file before it is uploaded.
# - script-src admits the import map and its module scripts by nonce; Turbo
#   and Stimulus add no inline script. The nonce is per session, so it stays
#   the same across Turbo visits (Turbo keeps the head it first loaded).
# - style-src allows inline styles: the editor and Turbo's progress bar set
#   them, and styles cannot fetch from elsewhere under the rest of this.
# - connect-src 'self' covers uploads and the Action Cable socket.
# Stored files are sent with their own, stricter policy (Upload::Serving).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.img_src     :self, :data, :blob
    policy.font_src    :self, :data
    policy.media_src   :self
    policy.script_src  :self
    policy.style_src   :self, :unsafe_inline
    policy.connect_src :self
    policy.object_src  :none
    policy.frame_src   :none
    policy.frame_ancestors :none
    policy.base_uri    :self
    policy.form_action :self
  end

  config.content_security_policy_nonce_generator = ->(request) { request.session.id.to_s.presence || SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[ script-src ]
end
