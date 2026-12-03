# Lucide icons (ISC, app/assets/images/icons/LICENSE) and Cairn's mark,
# rendered inline so they take the text color. Each file is read once.
module IconsHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")
  SVGS = Concurrent::Map.new
  INLINE_SVGS = {
    "calendar" => '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2v4"/><path d="M16 2v4"/><rect width="18" height="18" x="3" y="4" rx="2"/><path d="M3 10h18"/></svg>',
    "help-circle" => '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/><path d="M12 17h.01"/></svg>'
  }.freeze

  # icon("pin") is a decorative <svg class="icon">: the button or link around
  # it carries the words, or an aria-label when it has none.
  def icon(name, **options)
    key = File.basename(name.to_s)
    svg = SVGS.compute_if_absent("icon:#{key}") do
      raw = INLINE_SVGS[key] || File.read(ICON_DIR.join("#{key}.svg")).strip
      raw
        .sub(/ width="24" height="24"/, "")
        .sub("<svg ", %(<svg aria-hidden="true" focusable="false" ))
    end
    classes = ERB::Util.html_escape([ "icon", options[:class] ].compact.join(" "))
    svg.sub("<svg ", %(<svg class="#{classes}" )).html_safe # rubocop:disable Rails/OutputSafety -- our own SVG files, class escaped
  end

  # The mark beside the wordmark in the header, in the accent color of each theme.
  def brand_mark
    SVGS.compute_if_absent("mark") do
      File.read(Rails.root.join("app/assets/images/cairn-mark.svg")).strip
        .sub(/fill="#[0-9a-f]{6}"/i, %(fill="currentColor"))
        .sub(/ role="img" aria-label="Cairn"/, %( aria-hidden="true" focusable="false" class="site-name__mark"))
    end.html_safe # rubocop:disable Rails/OutputSafety -- our own SVG file
  end

  # The full logo on the sign-in, first-run and join pages: the on-dark
  # variant in the dark theme.
  def brand_logo
    tag.picture(class: "brand-logo") do
      safe_join([
        tag.source(srcset: image_path("cairn-logo-on-dark.svg"), media: "(prefers-color-scheme: dark)"),
        image_tag("cairn-logo.svg", alt: "Cairn", width: 110, height: 32)
      ])
    end
  end
end
