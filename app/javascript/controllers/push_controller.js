import { Controller } from "@hotwired/stimulus"

// Push on this device (M10): registers Cairn's service worker, asks the
// browser for permission, subscribes with this install's VAPID public key and
// posts the subscription to Cairn. Marks this device in the list of devices.
export default class extends Controller {
  static targets = [ "status", "button" ]
  static values = { key: String, url: String }

  async connect() {
    if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
      this.say("This browser cannot get push here. On an iPhone or iPad, open Cairn from the Home Screen.")
      return
    }
    try {
      const registration = await this.pushRegistration()
      const subscription = await registration.pushManager.getSubscription()
      const row = subscription && document.querySelector(`[data-endpoint="${CSS.escape(subscription.endpoint)}"]`)
      if (row) {
        row.classList.add("device--this")
        this.say("Push is on for this device.")
      } else if (Notification.permission === "denied") {
        this.say("Notifications are blocked for Cairn in this browser's settings.")
      } else {
        this.say("Push is off for this device.")
        this.buttonTarget.hidden = false
      }
    } catch (error) {
      this.say(`This browser cannot get push: ${error.message}`)
    }
  }

  async pushRegistration() {
    // Chrome can leave register() pending even when Cairn's worker is active.
    const registration = await navigator.serviceWorker.getRegistration("/")
    if (registration?.active?.scriptURL === `${location.origin}/service-worker.js`) return registration

    return navigator.serviceWorker.register("/service-worker.js", { scope: "/" })
  }

  async enable() {
    this.buttonTarget.disabled = true
    try {
      const permission = await Notification.requestPermission()
      if (permission !== "granted") {
        this.say("Notifications were not allowed, so push stays off.")
        return
      }
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.getSubscription() ||
        await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: this.applicationServerKey })
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": this.csrfToken },
        body: JSON.stringify(subscription.toJSON())
      })
      if (!response.ok) throw new Error(`Cairn answered ${response.status}`)
      window.Turbo.visit(window.location.href, { action: "replace" })
    } catch (error) {
      this.say(`Push could not be turned on: ${error.message}`)
    } finally {
      this.buttonTarget.disabled = false
    }
  }

  say(text) {
    this.statusTarget.textContent = text
  }

  get csrfToken() {
    return document.querySelector("meta[name=csrf-token]")?.content
  }

  // The VAPID key is URL-safe base64; the browser wants its bytes.
  get applicationServerKey() {
    const base64 = this.keyValue.replace(/-/g, "+").replace(/_/g, "/")
    const padded = base64 + "=".repeat((4 - base64.length % 4) % 4)
    return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0))
  }
}
