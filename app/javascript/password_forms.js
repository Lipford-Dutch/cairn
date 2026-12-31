// What was typed in a form with a password in it is gone once its page has been
// left, also when the browser brings that page back. What a password manager
// fills in is not touched: it comes when the form is used.
const empty = () => document.querySelectorAll("form:has(input[type=password])").forEach((form) => form.reset())

document.addEventListener("turbo:before-cache", empty)
window.addEventListener("pageshow", (event) => {
  if (event.persisted || performance.getEntriesByType("navigation")[0]?.type !== "navigate") empty()
})
