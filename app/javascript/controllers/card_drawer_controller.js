import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { rawResponseMemberMismatch, replacePageForMemberChange } from "signed_in"

// Slide-over quick-peek drawer for board cards backed by <turbo-frame id="card_drawer">.
// Manages dialog semantics, focus move/restore, loading placeholder, and ?card=:id URL sync.
// The drawer is data-turbo-permanent, so a live refresh leaves it open. An
// edit made in it refreshes the board behind it: the broadcast refresh that
// edit causes is skipped by Turbo, because it came from this page's request.
// Each refresh of the board also brings the open card up to date, morphed in
// place so what is being typed, the focus and the scroll stay
// (preserve_open_controller keeps fields and open menus).
// j / k (and the down and up arrows) open the next and previous card in the
// same column (or table), skipping cards the filter hides.
const NEXT_KEYS = [ "j", "ArrowDown" ]
const PREVIOUS_KEYS = [ "k", "ArrowUp" ]
const CARD_PAGE = /\/cards\/\d+$/

// Turbo can replace the controller while a save is in flight. Share board
// paths and request IDs until the restored board can catch up.
const cutOff = new Map()
const staleBoards = new Set()

export default class extends Controller {
  static targets = [ "drawer", "backdrop", "frame", "bar" ]

  // Before connect: Stimulus tells of the targets first.
  initialize() {
    this.boardPath = location.pathname
    this.boardURL = this.viewURL(location)
    this.previousFocus = null
    this.cardId = null
    // How many saves there were, how many the last refresh asked for has in
    // it, and how many the board shows.
    this.saves = this.asked = this.shown = 0
    this.onFocusIn = (event) => {
      if (!this.isOpen || this.drawerTarget.contains(event.target) || event.target.closest("dialog[open]")) return
      this.drawerTarget.focus()
    }
    this.onKeydown = (event) => {
      if (!this.isOpen || event.defaultPrevented || event.target.closest?.("dialog")) return
      if (event.key === "Tab") {
        this.keepTabInside(event)
      } else if (event.key === "Escape") {
        event.preventDefault()
        this.close()
      } else if (this.isStepKey(event)) {
        const step = NEXT_KEYS.includes(event.key) ? 1 : -1
        if (this.step(step)) event.preventDefault()
      }
    }
    // What is being saved comes back newer than a refresh asked for before it.
    // Each is kept with the id its live refresh will carry, which Turbo gives
    // the request just after this event.
    this.saving = new Map()
    this.savingDuringBack = new WeakSet()
    // Keep a rejected save from replacing the form with a missing frame.
    this.onResponse = (event) => {
      const form = event.target
      if (!form.matches("form") || form.method === "get" || this.leavesPage(form)) return
      const response = event.detail.fetchResponse
      if (response?.succeeded) {
        // A late save must not replace another draft, even if the drawer
        // has already returned. The next board refresh morphs the card.
        if (this.savingDuringBack.has(form)) event.preventDefault()
        return
      }

      if (response) event.preventDefault()
      this.showSaveError(form, response)
    }
    this.onSubmitStart = (event) => {
      const submission = event.detail.formSubmission
      if (submission.formElement.method === "get") return // looking for a card changes nothing
      document.addEventListener("turbo:submit-end", this.onSubmitEnd)
      this.saving.set(submission, null)
      queueMicrotask(() => {
        if (this.saving.has(submission)) this.saving.set(submission, Array.from(Turbo.session.recentRequests).at(-1))
      })
      this.cardRequest?.abort()
    }
    // On the document: a form that left the page while it was being saved (a
    // later search answer took its place) ends there, not in the drawer.
    this.onSubmitEnd = (event) => {
      const submission = event.detail.formSubmission
      if (!this.saving.has(submission)) return
      const requestId = this.saving.get(submission)
      this.saving.delete(submission)
      const form = submission.formElement
      if (this.savingDuringBack.delete(form) && event.detail.success && form.matches(".step-add")) {
        // The response would normally replace the form. Leave any newer draft alone.
        if (form.elements["step[title]"].value === submission.body.get("step[title]")) form.reset()
      }
      if (!this.saving.size) document.removeEventListener("turbo:submit-end", this.onSubmitEnd)
      // Neither true nor false when another form in the drawer cut it off.
      // The server saves it all the same, now or later (onLiveRefresh).
      if (event.detail.success === false || this.leavesPage(submission.formElement)) return
      if (event.detail.success === undefined && requestId) {
        for (const id of cutOff.keys()) if (!Turbo.session.recentRequests.has(id)) cutOff.delete(id)
        cutOff.set(requestId, this.boardPath)
      }
      staleBoards.add(this.boardPath)
      document.dispatchEvent(new Event("cairn:drawer-saved"))
    }
    this.onOnline = () => { if (this.boardStale) this.refreshBoard() }
    this.onVisible = () => { if (!document.hidden && this.failedRefresh) this.refreshBoard() }
    this.onSaved = () => {
      if (staleBoards.delete(this.boardPath)) this.boardChanged()
    }
    // The live refresh of a save that was cut off says that it is done now.
    this.onLiveRefresh = (event) => {
      const stream = event.detail.newStream
      if (stream.action === "refresh" && cutOff.get(stream.requestId) === this.boardPath) {
        cutOff.delete(stream.requestId)
        this.boardChanged()
      }
    }
    this.onFilter = () => {
      this.boardURL = this.viewURL(location)
      this.refreshHere()
    }
    // A visit that replaces the page with the address it is on: a refresh, after
    // a save here or a change by someone else.
    this.onVisit = ({ detail: { url, action } }) => {
      this.refresh = action === "replace" && this.sameAddress(url, location) ? Turbo.session.navigator.currentVisit : null
    }
    this.onMorph = () => {
      this.stopRetry()
      this.boardURL = this.viewURL(location)
      this.shown = this.asked
      // Or Back, to close the drawer, brings the board as it was before.
      const cache = Turbo.session.view.snapshotCache
      for (const url of cache.keys) {
        if (new URL(url).pathname === this.boardPath) cache.evict(url)
      }
      this.refreshCard()
    }
    // A save made while the board was being refreshed is not in that refresh.
    // Turbo forgets the visit just after this event.
    this.onLoad = () => setTimeout(() => {
      if (this.element.isConnected && !this.failedRefresh && this.boardStale) this.refreshBoard()
    })
    this.onFrameLoad = (event) => {
      if (!this.isOpen || event.target !== this.frameTarget || !this.showingRequestedCard) return
      if (this.frameTarget.contains(document.activeElement)) return
      const focusable = this.drawerTarget.querySelector("[data-action*='card-drawer#close'], a[href], button:not([disabled]), input:not([disabled])")
      ;(focusable || this.drawerTarget).focus()
    }
    // Only the card asked for last is drawn, or the one on screen: j or k can be
    // lost, and a save in the card that stayed must show. Another card's answer,
    // to a save or to opening it, would take the place of what is being typed.
    // Opening a card does not always cancel the one before
    // (command_palette_controller.js).
    this.onFrameRender = (event) => {
      if (event.target !== this.frameTarget) return
      const { render } = event.detail
      event.detail.render = (frame, incoming) => {
        // Look at the screen here, as it is drawn: another card may have come
        // on it since the answer arrived.
        const [ card, shown ] = [ incoming, frame ].map((part) => part.querySelector("[data-drawer-card-id]")?.dataset.drawerCardId)
        if (!card || card === frame.openCard || card === shown) render(frame, incoming)
      }
    }
    // The same for an answer without a card, such as an error page. One that
    // was sent on elsewhere, as to sign in, can be the last card's own.
    this.onFrameMissing = (event) => {
      if (event.target !== this.frameTarget) return
      const { url, redirected } = event.detail.response
      if (!redirected && CARD_PAGE.test(new URL(url).pathname) && url !== this.frameTarget.openURL) event.preventDefault()
    }
    this.keepOfflineDraft = (event) => {
      // Turbo starts its restore before our popstate listener. Pause the
      // request until we can keep the existing page instead.
      if (this.offlineDrawerBack) event.preventDefault()
    }
    // Turbo rethrows the same fetch error even when we handle the visit.
    const handledFailures = new WeakSet()
    this.onBoardRejection = (event) => {
      if (handledFailures.delete(event.reason)) event.preventDefault()
    }
    // A lost connection can make Turbo reload the whole page. During a
    // restart a proxy's error page would replace it on the next retry.
    this.onBoardError = (event) => {
      const visit = Turbo.session.navigator.currentVisit
      if (!visit || visit.location.pathname !== this.boardPath) return
      const response = event.detail.fetchResponse
      if (response) {
        // Only page visits target the document root. Leave forms, frames,
        // prefetches, redirects and access errors to Turbo.
        if (event.target !== document.documentElement || !response.serverError || response.redirected ||
            response.location.pathname !== this.boardPath) return
      } else if (visit.request !== event.detail.request) return
      const restore = visit.action === "restore"
      const card = visit.location.searchParams.get("card")
      if (!restore && !visit.isPageRefresh) return
      if (restore && card && (!this.hasFrameTarget || this.frameTarget.openCard !== card)) return

      event.preventDefault()
      if (event.detail.error instanceof TypeError) handledFailures.add(event.detail.error)
      // complete() fires turbo:load. Retry later, outside that load event.
      this.failedRefresh = true
      this.scheduleRetry()
      if (restore) this.keepDisplayedBoard(visit.location)
      visit.complete()
    }
    this.onBeforeCache = () => {
      if (!this.isOpen && this.hasFrameTarget && !this.frameTarget.keptCardId) this.clearFrame()
    }
    // Turbo loads the board again for an entry of its own, and the card opens
    // with it (frameTargetConnected); here too, it would be cut short.
    this.onPopstate = (event) => {
      if (this.offlineDrawerBack) {
        const visit = Turbo.session.navigator.currentVisit
        visit.cancelRender()
        this.setCardQueryParam(this.cardId, true)
        visit.complete()
        return
      }
      const cardId = new URLSearchParams(window.location.search).get("card")
      if (cardId) {
        if (!event.state?.turbo) {
          this.openCardById(cardId, { pushUrl: false })
        } else if (!this.isOpen && this.hasFrameTarget && this.frameTarget.openCard === cardId) {
          // Forward can cancel Back before a failed restore marks the draft as kept.
          this.frameTarget.keptCardId = cardId
        }
      } else if (this.isOpen) {
        this.close({ back: true })
      }
    }
  }

  connect() {
    document.addEventListener("focusin", this.onFocusIn)
    this.element.addEventListener("card-filter:change", this.onFilter)
    document.addEventListener("keydown", this.onKeydown)
    document.addEventListener("turbo:morph", this.onMorph)
    document.addEventListener("turbo:load", this.onLoad)
    document.addEventListener("turbo:before-fetch-request", this.keepOfflineDraft)
    document.addEventListener("turbo:before-fetch-response", this.onBoardError)
    document.addEventListener("turbo:fetch-request-error", this.onBoardError)
    document.addEventListener("turbo:before-cache", this.onBeforeCache)
    window.addEventListener("popstate", this.onPopstate)
    document.addEventListener("turbo:visit", this.onVisit)
    window.addEventListener("unhandledrejection", this.onBoardRejection)
    window.addEventListener("online", this.onOnline)
    document.addEventListener("visibilitychange", this.onVisible)
    document.addEventListener("cairn:drawer-saved", this.onSaved)
    document.addEventListener("turbo:before-stream-render", this.onLiveRefresh)
    if (staleBoards.delete(this.boardPath) || Array.from(cutOff.values()).includes(this.boardPath)) {
      this.saves += 1
      this.onLoad()
    }
  }

  // The card is editable as soon as its markup lands. Back must keep
  // those edits even before Turbo fires frame-load on a later paint. Nor may
  // Turbo load the card again over them, as it does when Forward brings back a
  // frame whose load is not complete; refreshCard brings the card up to date.
  barTargetConnected() {
    if (!this.showingRequestedCard) return
    this.drawerTarget.removeAttribute("aria-busy")
    this.frameTarget.setAttribute("complete", "")
  }

  // Back can reconnect the old card while j or k is still loading the next one.
  get showingRequestedCard() {
    return this.hasBarTarget && this.barTarget.dataset.drawerCardId === this.frameTarget.openCard
  }

  // With the page, or a moment after it: Turbo takes the drawer, which is
  // permanent, out while it puts another page of the board in.
  frameTargetConnected(frame) {
    frame.addEventListener("turbo:before-fetch-response", this.onResponse)
    frame.addEventListener("turbo:fetch-request-error", this.onResponse)
    frame.addEventListener("turbo:frame-load", this.onFrameLoad)
    frame.addEventListener("turbo:before-frame-render", this.onFrameRender)
    frame.addEventListener("turbo:frame-missing", this.onFrameMissing)
    frame.addEventListener("turbo:submit-start", this.onSubmitStart)
    const cardId = new URLSearchParams(window.location.search).get("card")
    if (!cardId || cardId === this.cardId) return
    // The permanent drawer outlives the controller. Forward can bring back
    // a draft we kept hidden while the person was typing on the board.
    if (frame.keptCardId === cardId) this.reopenCard(cardId)
    else if (this.isOpen && frame.openCard === cardId) this.cardId = cardId
    else this.openCardById(cardId, { pushUrl: false })
  }

  frameTargetDisconnected(frame) {
    frame.removeEventListener("turbo:before-fetch-response", this.onResponse)
    frame.removeEventListener("turbo:fetch-request-error", this.onResponse)
    frame.removeEventListener("turbo:frame-load", this.onFrameLoad)
    frame.removeEventListener("turbo:before-frame-render", this.onFrameRender)
    frame.removeEventListener("turbo:frame-missing", this.onFrameMissing)
    frame.removeEventListener("turbo:submit-start", this.onSubmitStart)
  }

  disconnect() {
    this.element.removeEventListener("card-filter:change", this.onFilter)
    this.cardRequest?.abort()
    document.removeEventListener("focusin", this.onFocusIn)
    document.removeEventListener("keydown", this.onKeydown)
    document.removeEventListener("turbo:morph", this.onMorph)
    document.removeEventListener("turbo:load", this.onLoad)
    document.removeEventListener("turbo:before-fetch-request", this.keepOfflineDraft)
    document.removeEventListener("turbo:before-fetch-response", this.onBoardError)
    document.removeEventListener("turbo:fetch-request-error", this.onBoardError)
    document.removeEventListener("turbo:before-cache", this.onBeforeCache)
    window.removeEventListener("popstate", this.onPopstate)
    document.removeEventListener("turbo:visit", this.onVisit)
    window.removeEventListener("unhandledrejection", this.onBoardRejection)
    window.removeEventListener("online", this.onOnline)
    document.removeEventListener("visibilitychange", this.onVisible)
    if (this.boardStale) staleBoards.add(this.boardPath)
    this.stopRetry()
    document.removeEventListener("cairn:drawer-saved", this.onSaved)
    document.removeEventListener("turbo:before-stream-render", this.onLiveRefresh)
  }

  keepDisplayedBoard(destination) {
    if (this.isOpen && this.drawerTarget.hasAttribute("aria-busy")) this.close({ back: true })
    if (this.viewURL(destination) !== this.boardURL) {
      Turbo.session.history.push(new URL(this.boardURL))
      return
    }
    if (!this.hasFrameTarget || !this.frameTarget.openCard) return

    // If the person started something else during Back, keep the draft
    // out of the way, even after the board catches up. Forward reopens it.
    const focus = document.activeElement
    if (!destination.searchParams.has("card") && !this.isOpen && focus !== this.previousFocus && focus !== document.body) {
      this.frameTarget.keptCardId = this.frameTarget.openCard
      return
    }
    this.cardId = this.frameTarget.openCard
    this.setCardQueryParam(this.cardId, true)
    if (!this.isOpen) this.revealDrawer()
  }

  open(event) {
    // Allow cmd/ctrl/shift/middle-click to open the full card page in a new tab.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return

    this.previousFocus = event.currentTarget
    const cardId = event.currentTarget.closest("[data-card-id]")?.dataset.cardId
    if (cardId && this.hasFrameTarget && this.frameTarget.keptCardId === cardId) {
      event.preventDefault()
      this.setCardQueryParam(cardId, true)
      this.reopenCard(cardId)
      return
    }
    this.showDrawer({ cardId, url: event.currentTarget.href, pushUrl: true })
  }

  reopenCard(cardId) {
    this.cardId = cardId
    this.previousFocus = this.linkFor(cardId)
    this.revealDrawer()
    this.refreshCard()
  }

  openCardById(cardId, { pushUrl = true } = {}) {
    const link = this.linkFor(cardId)
    if (!link) return

    this.previousFocus = link
    this.showDrawer({ cardId, url: link.href, pushUrl })
    if (this.hasFrameTarget) {
      this.frameTarget.src = link.href
    }
  }

  // Opens the next (1) or previous (-1) visible card in the open card's
  // column, or in the table. Returns whether there was one.
  step(offset) {
    const current = this.cardId && this.element.querySelector(`[data-card-id="${CSS.escape(this.cardId)}"]`)
    if (!current) return false

    const list = current.closest(".card-list, tbody")
    const siblings = Array.from(list.querySelectorAll(":scope > [data-card-id]")).filter((item) => !item.hidden)
    const target = siblings[siblings.indexOf(current) + offset]
    const link = target?.querySelector("a[data-turbo-frame='card_drawer']")
    if (!link) return false

    this.previousFocus = link
    this.cardId = this.frameTarget.openCard = target.dataset.cardId
    this.frameTarget.openURL = link.href
    this.drawerTarget.setAttribute("aria-busy", "true")
    this.setCardQueryParam(this.cardId, false)
    this.frameTarget.src = link.href
    return true
  }

  showDrawer({ cardId = null, url = null, pushUrl = true } = {}) {
    this.cardId = cardId
    this.drawerTarget.setAttribute("aria-busy", "true")
    if (this.hasFrameTarget) {
      if (this.frameTarget.openCard) this.clearFrame()
      this.frameTarget.openCard = cardId
      this.frameTarget.openURL = url
      this.frameTarget.innerHTML = '<div class="card-drawer__loading" role="status" aria-live="polite"><p class="muted">Loading card…</p></div>'
    }
    this.revealDrawer()
    if (cardId && pushUrl) this.setCardQueryParam(cardId, true)
  }

  revealDrawer() {
    if (this.hasFrameTarget) this.frameTarget.keptCardId = null
    this.drawerTarget.hidden = false
    this.backdropTarget.hidden = false
    requestAnimationFrame(() => {
      this.drawerTarget.classList.add("card-drawer--open")
      this.backdropTarget.classList.add("card-drawer-backdrop--open")
      this.drawerTarget.focus()
    })
  }

  clearFrame() {
    this.frameTarget.keptCardId = null
    this.frameTarget.openCard = this.frameTarget.openURL = null
    this.frameTarget.innerHTML = ""
    this.frameTarget.removeAttribute("src")
  }

  close({ back = false } = {}) {
    if (!this.isOpen) return
    this.cardRequest?.abort()
    const returnTo = this.linkFor(this.cardId) || this.previousFocus
    this.cardId = null
    this.drawerTarget.classList.remove("card-drawer--open")
    this.backdropTarget.classList.remove("card-drawer-backdrop--open")
    if (back && this.hasFrameTarget && this.drawerTarget.hasAttribute("aria-busy")) this.clearFrame()
    if (back) {
      for (const submission of this.saving.keys()) this.savingDuringBack.add(submission.formElement)
    }
    this.drawerTarget.hidden = true
    this.backdropTarget.hidden = true
    this.drawerTarget.removeAttribute("aria-busy")
    // Back hides the drawer immediately, but only discard the draft when
    // the board arrives or another card takes its place.
    if (!back) {
      if (this.hasFrameTarget) this.clearFrame()
      this.setCardQueryParam(null, false)
    }
    if (this.boardStale) this.refreshBoard()
    returnTo?.focus()
    if (!back) this.previousFocus = null
  }

  setCardQueryParam(cardId, push) {
    const url = new URL(window.location.href)
    this.boardURL = this.viewURL(url)
    if (cardId) {
      if (url.searchParams.get("card") === String(cardId)) return
      url.searchParams.set("card", cardId)
    } else {
      if (!url.searchParams.has("card")) return
      url.searchParams.delete("card")
    }
    // Through Turbo, whose own note in the entry is what makes Back from a
    // later page load the board again.
    const history = Turbo.session.history
    if (push) {
      history.push(url)
    } else {
      history.replace(url, history.restorationIdentifier)
    }
    this.refreshHere()
  }

  boardChanged() {
    this.saves += 1
    this.refreshBoard()
  }

  // A lost connection can recover without the browser ever reporting offline.
  // Back off until the board morphs, even if a visit prevented one attempt.
  scheduleRetry() {
    if (this.retryTimer) return
    this.retryDelay = this.retryDelay ? Math.min(this.retryDelay * 2, 30000) : 1000
    this.retryTimer = setTimeout(() => {
      this.retryTimer = null
      if (!this.failedRefresh || !this.element.isConnected) return
      if (!document.hidden) this.refreshBoard()
      this.scheduleRetry()
    }, this.retryDelay)
  }

  stopRetry() {
    clearTimeout(this.retryTimer)
    this.retryTimer = this.retryDelay = null
    this.failedRefresh = false
  }

  // Morphs the board from the server, as a live refresh does. Turbo skips it
  // while another visit runs; onLoad asks again after that one, and closing
  // the drawer tries once more if no morph landed.
  refreshBoard() {
    const session = window.Turbo?.session
    if (!session || session.navigator.currentVisit) return
    if (!navigator.onLine) return this.refreshBoardIfReachable()

    this.asked = this.saves
    session.refresh(document.baseURI)
  }

  // Offline, Turbo would put the browser's own error page in place of what is
  // being typed, so ask first: a Cairn on this machine still answers. If it
  // does not, the board waits for the connection (onOnline).
  async refreshBoardIfReachable() {
    const saves = this.saves
    const reached = await fetch("/up", { cache: "no-store" }).then((response) => response.ok, () => false)
    if (!reached || !this.element.isConnected || this.saves !== saves || Turbo.session.navigator.currentVisit) return

    this.asked = saves
    Turbo.session.refresh(document.baseURI)
  }

  // Turbo writes a refresh's address into the entry when it draws the answer, over
  // the one set meanwhile. So a refresh on its way is told the new address.
  // Visit#location is Turbo's own: changeHistory reads it in 8.0.23, and in its
  // main branch at 5fef20d. Look there again when Turbo is updated.
  refreshHere() {
    if (this.refresh && this.refresh === Turbo.session.navigator.currentVisit) this.refresh.location = new URL(location.href)
  }

  // Whether two addresses ask for the same, in whatever order, at the same place.
  sameAddress(...addresses) {
    const [ one, other ] = addresses.map((address) => {
      const { origin, pathname, searchParams, hash } = new URL(address)
      searchParams.sort()
      return `${origin}${pathname}?${searchParams}${hash}`
    })
    return one === other
  }

  viewURL(location) {
    const url = new URL(location.href)
    url.searchParams.delete("card")
    url.searchParams.sort()
    url.hash = ""
    return url.href
  }

  get offlineDrawerBack() {
    return !navigator.onLine && this.isOpen && !this.drawerTarget.hasAttribute("aria-busy") &&
      this.viewURL(location) === this.boardURL &&
      !new URLSearchParams(location.search).has("card") && Turbo.session.navigator.currentVisit?.action === "restore"
  }

  get boardStale() {
    return this.failedRefresh || this.shown < this.saves
  }

  // Fetches the open card again and morphs it into the drawer. A card that
  // is gone keeps the drawer, and anything typed in it, and says so.
  async refreshCard() {
    // Turbo may be changing the page: the drawer, or what is in it, can be out.
    // While a save is on its way, its own answer brings the card.
    if (!this.isOpen || !this.hasFrameTarget || this.saving.size) return
    if ("withheld" in document.documentElement.dataset) return
    // Not the frame's src, which a late answer to an earlier card changes.
    const url = this.frameTarget.openURL
    if (!url || !this.showingRequestedCard || this.drawerTarget.hasAttribute("aria-busy")) return

    this.cardRequest?.abort()
    const request = this.cardRequest = new AbortController()
    try {
      const response = await fetch(url, { headers: { "Accept": "text/html", "Turbo-Frame": this.frameTarget.id }, signal: request.signal })
      if (request.signal.aborted || !this.hasFrameTarget || this.frameTarget.openURL !== url) return
      if (rawResponseMemberMismatch(response)) {
        replacePageForMemberChange(response.redirected ? response.url : location.href)
        return
      }
      const page = new DOMParser().parseFromString(await response.text(), "text/html")
      if (request.signal.aborted || !this.hasFrameTarget || this.frameTarget.openURL !== url) return
      if ("withheld" in document.documentElement.dataset) return
      if (rawResponseMemberMismatch(response)) {
        replacePageForMemberChange(response.redirected ? response.url : location.href)
        return
      }
      if (response.status === 404) return this.sayGone()

      const card = response.ok && page.getElementById(this.frameTarget.id)
      // A morph preserves typed fields. Never carry them across cards.
      const incoming = card && card.querySelector("[data-drawer-card-id]")
      if (incoming && this.showingRequestedCard && incoming.dataset.drawerCardId === this.frameTarget.openCard) {
        Turbo.morphTurboFrameElements(this.frameTarget, card)
      }
    } catch {
      // Closed, saved or offline meanwhile: the next refresh tries again.
    }
  }

  async showSaveError(form, result) {
    const response = result?.response
    let message = response ? "Could not save. Try again." : "Could not save. Check your connection and try again."
    if (response?.status === 422 && response.headers.get("Content-Type")?.startsWith("text/plain")) {
      message = await response.text().catch(() => message)
    }
    if (!form.isConnected) return

    form.querySelector("[data-save-error]")?.remove()
    const alert = document.createElement("div")
    alert.dataset.saveError = ""
    alert.className = "form-errors"
    alert.setAttribute("role", "alert")
    alert.textContent = message
    form.append(alert)
    alert.scrollIntoView({ block: "nearest" })
  }

  sayGone() {
    if (this.frameTarget.querySelector("#card-gone-notice")) return

    const notice = document.createElement("p")
    notice.id = "card-gone-notice"
    notice.className = "flash flash--alert card-drawer__gone"
    notice.setAttribute("role", "alert")
    notice.textContent = "This card was moved to the trash, or you can no longer see it. Copy anything you were typing before you close it."
    this.frameTarget.append(notice)
  }

  // A form that takes the whole page somewhere (Open full page, Archive,
  // Move to trash) needs no refresh of the board.
  leavesPage(form) {
    const frame = form?.closest?.("form")?.getAttribute("data-turbo-frame")
    return frame === "_top"
  }

  // The frame, its menus and its forms can change while the drawer is open.
  // Let the browser handle Tab between controls and wrap only at the ends.
  keepTabInside(event) {
    const drawer = this.drawerTarget
    const candidates = drawer.querySelectorAll("a[href], button, input, select, textarea, summary, [tabindex], [contenteditable=true]")
    const controls = Array.from(candidates).filter((el) =>
      (el.tabIndex >= 0 || el.isContentEditable) && !el.matches(":disabled") && !el.closest("[inert]") && el.checkVisibility({ visibilityProperty: true })
    )
    const edge = event.shiftKey ? controls[0] : controls.at(-1)
    if (event.target !== edge && event.target !== drawer && drawer.contains(event.target)) return

    event.preventDefault()
    const next = event.shiftKey ? controls.at(-1) : controls[0]
    ;(next || drawer).focus()
  }

  isStepKey(event) {
    if (!NEXT_KEYS.includes(event.key) && !PREVIOUS_KEYS.includes(event.key)) return false
    if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey || event.isComposing) return false
    // Typing, a menu, and a step's or card's move handle keep their keys.
    const target = event.target
    if (target.closest?.("input, textarea, select, [contenteditable], lexxy-editor, details[open], .drag-handle")) return false
    return true
  }

  linkFor(cardId) {
    return this.element.querySelector(`[data-card-id="${CSS.escape(String(cardId))}"] a[data-turbo-frame="card_drawer"]`)
  }

  get isOpen() {
    return this.hasDrawerTarget && !this.drawerTarget.hidden
  }
}
