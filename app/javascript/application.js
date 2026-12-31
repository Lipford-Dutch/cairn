// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "confirm"
import "password_forms"
import "signed_in"
import "kept_page"
import "controllers"

// The live refresh this page's own save caused. Turbo skips it, but only
// after its debounce, which keeps the last refresh of several close together:
// one asked for just before (by the card drawer, or by what someone else
// changed) was dropped with it. So it is taken out before it gets there.
document.addEventListener("turbo:before-stream-render", (event) => {
  const stream = event.detail.newStream
  if (stream.action === "refresh" && Turbo.session.recentRequests.has(stream.requestId)) event.preventDefault()
})

// The formatted-text editor. Mentions are application/vnd.cairn.mention
// attachments, and an image is only ever a stored file, never a remote URL.
import { configure } from "lexxy"
configure({
  global: { attachmentContentTypeNamespace: "cairn" },
  default: { remoteImages: false }
})
