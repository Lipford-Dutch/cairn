// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// The formatted-text editor. Mentions are application/vnd.cairn.mention
// attachments, and an image is only ever a stored file, never a remote URL.
import { configure } from "lexxy"
configure({
  global: { attachmentContentTypeNamespace: "cairn" },
  default: { remoteImages: false }
})
