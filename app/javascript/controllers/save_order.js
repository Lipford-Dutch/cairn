import { Turbo } from "@hotwired/turbo-rails"

export async function saveOrder(url, body) {
  const csrfToken = document.querySelector("meta[name=csrf-token]")?.content
  const response = await fetch(url, {
    method: "PATCH",
    body,
    headers: { "X-CSRF-Token": csrfToken, Accept: "application/json" },
    credentials: "same-origin"
  }).catch(() => null)

  if (response?.ok) return

  // Show the error on the restored page so the visit doesn't erase it.
  document.addEventListener("turbo:load", () => {
    const alert = document.createElement("div")
    alert.className = "flash flash--alert"
    alert.setAttribute("role", "alert")
    alert.setAttribute("data-turbo-temporary", "")
    alert.textContent = "Could not save the new order."
    document.querySelector("#main").prepend(alert)
  }, { once: true })
  Turbo.visit(window.location.href, { action: "replace" })
}
