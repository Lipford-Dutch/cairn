import { Controller } from "@hotwired/stimulus"

// Push on this device (M10): registers Cairn's service worker, asks the
// browser for permission, subscribes with this install's VAPID public key and
// posts the subscription to Cairn. Marks this device in the list of devices.
export default class extends Controller {
  static targets = [ "status", "button" ]
  static values = { key: String, url: String }

  // Turbo reconnects a copy of the page. The browser's back/forward cache
  // instead resumes the original document and fires pageshow.
  beforeCache() {
    this.element.dataset.pushStale = "true"
  }

  restore(event) {
    if (event.persisted) this.refreshDevices()
  }

  // Enable can finish after Back has replaced this controller. Refresh the
  // current device list, leaving unsaved preferences outside the frame.
  refreshDevices() {
    const frame = document.getElementById("push_devices")
    if (!frame) return
    const button = frame.querySelector('[data-push-target="button"]')
    if (button) button.hidden = true
    frame.src = window.location.href
  }

  async connect() {
    if (this.element.dataset.pushStale) return this.refreshDevices()
    this.buttonTarget.hidden = true
    if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
      this.say("This browser cannot get push here. On an iPhone or iPad, open Cairn from the Home Screen.")
      return
    }
    try {
      this.registration = await this.pushRegistration()
      const subscription = await this.registration.pushManager.getSubscription()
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
    const scriptURL = `${location.origin}/service-worker.js`
    let registration = await navigator.serviceWorker.getRegistration("/")
    if (registration?.active?.scriptURL !== scriptURL) {
      registration = await navigator.serviceWorker.register(scriptURL, { scope: "/" })
    }

    // serviceWorker.ready can resolve to a different worker scoped to /settings/.
    const worker = [registration.active, registration.waiting, registration.installing]
      .find(candidate => candidate?.scriptURL === scriptURL)
    if (worker && worker.state !== "activated") await this.waitForActivation(worker)
    if (worker?.state !== "activated") throw new Error("Cairn's service worker did not start.")
    return registration
  }

  // A replacement can stay installed indefinitely while an older worker runs.
  waitForActivation(worker) {
    return new Promise(resolve => {
      const finish = () => {
        clearTimeout(timer)
        worker.removeEventListener("statechange", check)
        resolve()
      }
      const check = () => {
        if (worker.state === "activated" || worker.state === "redundant") finish()
      }
      const timer = setTimeout(finish, 15000)
      worker.addEventListener("statechange", check)
      check()
    })
  }

  async enable() {
    this.buttonTarget.disabled = true
    try {
      const permission = await Notification.requestPermission()
      if (permission !== "granted") {
        this.buttonTarget.hidden = permission === "denied"
        this.say("Notifications were not allowed, so push stays off.")
        return
      }
      const { pushManager } = this.registration
      const subscription = await pushManager.getSubscription() ||
        await pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: this.applicationServerKey })
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": this.csrfToken },
        body: JSON.stringify(subscription.toJSON())
      })
      if (!response.ok) throw new Error(`Cairn answered ${response.status}`)
      this.refreshDevices()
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
