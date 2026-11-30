// Cairn's service worker (M10): shows push notifications and opens the item
// when one is tapped. It fetches nothing and caches nothing.

// A push from Cairn is JSON: { title, body, path, tag } (Notification#push_payload).
self.addEventListener("push", (event) => {
  const data = event.data ? event.data.json() : {}
  event.waitUntil(self.registration.showNotification(data.title || "Cairn", {
    body: data.body || "",
    tag: data.tag,
    icon: "/icon.png",
    badge: "/icon.png",
    data: { path: data.path || "/" }
  }))
})

// Tapping a notification opens its item: in a Cairn window already showing it,
// else in a new one. Only Cairn's own pages are opened.
self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  const target = new URL(event.notification.data?.path || "/", self.location.origin)
  const url = target.origin === self.location.origin ? target.href : self.location.origin + "/"

  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((windows) => {
      const open = windows.find((client) => client.url === url && "focus" in client)
      return open ? open.focus() : self.clients.openWindow(url)
    })
  )
})
