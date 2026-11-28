# Research notes

Gathered 2026-11-28 by a web-research model working from a written brief, then
spot-checked by the orchestrating session. Treat anything not listed under
"Checked independently" as a lead with a source link, not as established fact:
follow the link before relying on it. Prices, limits and version numbers go stale.

## Checked independently

- Basecamp's pricing page on 2026-11-28 (fetched): Free is 1 project and 3 users; Freelancer $29 a month, 3 active projects, 5 users; Pro $79, 8 projects, 10 users; Pro Plus $99, 12 projects, 15 users; Pro Unlimited $199 a month billed annually, unlimited.
- Fizzy's source is public at `basecamp/fizzy` and its `LICENSE.md` is the O'Saasy licence: MIT-style terms plus a ban on offering it as a competing hosted service. It is not MIT (licence file read).
- Kanboard, Vikunja and Kaneo are active, each pushed to in the last week (GitHub API).
- Rails 8.1.4.1 is the current release and the `mcp` gem is at 1.12.0 (checked earlier the same day against GitHub and RubyGems).

## Not checked

- Licences and stacks of every tool in section 2 other than Fizzy.
- What Basecamp's API exposes, its rate limits and its export format.
- The agent integrations in section 4, including how Linear starts agent work.
- The drag-and-drop and ordering patterns in section 5: confirm in M3.
- Web Push support on iOS and Android.
- How Basecamp's client access and other tools' guest access behave.

---

## Research: self-hosted Basecamp-style PM (2026-11-28)

## 1. Basecamp today

Official pricing ([basecamp.com/pricing](https://basecamp.com/pricing)): flat per-account, no per-user fees. Clients count as users.

| Plan | Price | Active projects | Users | Storage |
|------|-------|-----------------|-------|---------|
| Free | $0 | 1 | 3 max | 1 GB |
| Freelancer | $29/mo | 3 | 5 | 10 GB |
| Pro | $79/mo | 8 | 10 | 25 GB |
| Pro Plus | $99/mo | 12 | 15 | 100 GB |
| Pro Unlimited | $199/mo billed annually; $329/mo monthly ([FAQ on same page](https://basecamp.com/pricing)) | Unlimited | Unlimited | 1 TB (+1 TB for $50/mo) |

Archived/deleted projects do not count. Freelancer lacks multiple tools per project, templates, and time tracking; Pro adds multiple tools and templates; Pro Plus adds time tracking; Pro Unlimited adds enhanced admin, priority support, onboarding.

Core tools on every package ([pricing page](https://basecamp.com/pricing); [help, updated 2026-11-27](https://5.basecamp-help.com/article/1176-creating-and-setting-up-a-project)): Message Board, To-dos, Docs & Files, Calendar, Chat, Card Table (kanban), Automatic Check-ins, plus Email Forwards and External Link. Also: Chats & Pings, Reports.

## 2. Open-source and source-available tools

**Fizzy (37signals)** — Source public at [github.com/basecamp/fizzy](https://github.com/basecamp/fizzy). Licence: O'Saasy ([LICENSE.md](https://raw.githubusercontent.com/basecamp/fizzy/main/LICENSE.md), © 2025): MIT-like rights plus a ban on competing SaaS. Stack: Ruby/Rails + Hotwire (repo topics). Self-host: ONCE installer, Docker, or Kamal ([README](https://github.com/basecamp/fizzy)). **May not be copied into an MIT project as MIT code**: the O'Saasy notice and SaaS restriction must travel with the Software; relicensing as pure MIT is not granted. Patterns are fair game; substantial copy is not.

| Tool | Licence | Stack | Self-host | Over-built for ~5 people? |
|------|---------|-------|-----------|---------------------------|
| **Plane** | AGPL-3.0 Community; commercial edition closed ([github.com/makeplane/plane](https://github.com/makeplane/plane)) | Django/React, Postgres, Redis, Docker multi-container | Docker Compose; heavier RAM | Yes — Linear/Jira-shaped |
| **Vikunja** | AGPL-3.0 ([LICENSE](https://raw.githubusercontent.com/go-vikunja/vikunja/main/LICENSE)) | Go; SQLite/MySQL/Postgres; one binary/container | Light | Closest “small” full task app; Pro add-on for some admin features (secondary sources) |
| **Kanboard** | MIT ([LICENSE](https://raw.githubusercontent.com/kanboard/kanboard/main/LICENSE)) | PHP + SQLite optional | Tiny VPS | Board-focused; lean |
| **Planka** | PLANKA Community / Fair Use 1.1 (May 20, 2025) + Commercial ([LICENSE.md](https://raw.githubusercontent.com/plankanban/planka/master/LICENSE.md)); not OSI | JS; Docker + Postgres | Easy | Kanban-only; SaaS hosting restricted |
| **WeKan** | MIT ([GitHub licence](https://github.com/wekan/wekan)) | Meteor/Node + MongoDB | Docker/Snap; more ops | Kanban-only |
| **Focalboard** | Mixed / “Other” on GitHub; last push 2026-05-18 ([API](https://api.github.com/repos/mattermost-community/focalboard)) | Go + TS; SQLite/Postgres | Standalone dormant | Avoid for new work |
| **Leantime** | AGPL-3.0 | PHP + MySQL | Docker | Strategy/timesheets — broader than needed |
| **Taiga** | MPL-2.0 back ([taiga-back](https://github.com/taigaio/taiga-back)); front commonly AGPL in comparisons | Django + Angular; Postgres | Multi-service | Scrum ceremony heavy |
| **OpenProject** | GPL-3.0 Community; Enterprise add-ons | Ruby; heavier stack | Multi-service | Full classic PM — over-built |
| **Kaneo** | MIT ([usekaneo/kaneo](https://github.com/usekaneo/kaneo)) | (young MIT kanban) | Docker | Worth watching as light MIT |

Smallest ops: Kanboard (PHP/SQLite), Vikunja (Go + SQLite), Kaneo (MIT). Fizzy is the closest UX cousin but source-available with SaaS lockout.

## 3. Getting data out of Basecamp

**API** ([github.com/basecamp/bc-api](https://github.com/basecamp/bc-api)): REST JSON at `https://3.basecampapi.com/{account_id}/`. Flat routes for todos, messages, todolists, card tables/columns/cards, documents, comments (`/recordings/{id}/comments`), people. Project “dock” exposes tools (`message_board`, `todoset`, `vault`, `schedule`, `chat`, `kanban_board`, `questionnaire`). Auth: OAuth 2.0 Bearer; docs also accept personal access tokens ([authentication.md](https://raw.githubusercontent.com/basecamp/bc3-api/master/sections/authentication.md)). User-Agent with app name + email/URL required. Access tokens ~2-week lifetime. Rate limits: dynamic; first common limit **50 requests / 10 s / IP**; 429 + `Retry-After` ([bc-api README](https://github.com/basecamp/bc-api)). Agents as `personable_type: Agent` with their own client-credentials tokens.

**Export** ([help, updated 2026-09-14](https://5.basecamp-help.com/article/1139-export-your-basecamp-data)): owners only; full **HTML** copy of selected/all projects (and separate Ping export). No official CSV/JSON bulk export. Migration via API or HTML scrape.

## 4. AI agents in project tools

- **Basecamp**: hosted MCP at `https://mcp.basecamp.com/mcp` (read-only or full); included on every plan ([basecamp.com/ai](https://basecamp.com/ai)). Agents are first-class people; CLI + skills for local agents. Strong: assign/move/comment as the agent. Weak: cloud MCP depends on Basecamp SaaS.
- **Linear**: official MCP `https://mcp.linear.app/mcp` (+ `/readonly`); OAuth 2.1 or API key ([linear.app docs via secondary](https://atomicagent.io/docs/mcp/linear/)). **Coding sessions** (paid): assign issue → agent runs in Linear’s sandbox → draft PR. Strong assign-to-agent loop; cloud-tied.
- **Jira/Atlassian**: remote MCP `https://mcp.atlassian.com/v2/mcp` — Jira/Confluence/etc.; permission-heavy.
- **Trello**: official Atlassian [trello-mcp-server](https://github.com/atlassian/trello-mcp-server) (cloud-hosted).
- **GitHub**: official [github/github-mcp-server](https://github.com/github/github-mcp-server); Projects via community servers (e.g. project-manager tools). Issues/PRs stronger than board UX.
- **Plane**: official [plane-mcp-server](https://github.com/makeplane/plane-mcp-server).

Well: Linear’s assign→work loop; Basecamp’s agent identity + MCP. Badly: most MCPs act as the signed-in user (no distinct agent member); cloud dependency; tool sprawl for agents.

## 5. Kanban without a heavy front end

Common pattern: **server-rendered HTML + SortableJS + Stimulus** (Hotwire) or **htmx + SortableJS** `end` event → POST/PATCH new order ([railsdesigner.com](https://railsdesigner.com/kanban-rails-hotwire/); [htmx Sortable example](https://phihung-htmx-examples.hf.space/sortable)).

**Storage**: integer `position` + `acts_as_list` (simple; multi-row updates on move); or **fractional indexing** / LexoRank-style keys (one-row update; rebalance when keys grow) ([avohq.io, 2026-11-10](https://avohq.io/blog/rails-drag-and-drop-reordering); Figma 2017 fractional indexing).

**Live**: Turbo Streams over Action Cable / Solid Cable — `turbo_stream_from` + `broadcast_*` replace/move card partials ([turbo.hotwired.dev handbook](https://turbo.hotwired.dev/handbook/streams)).

## 6. Notifications without paid services

**Web Push + VAPID**: generate your own keypair; no Apple Dev account for standard Web Push. iOS/iPadOS **16.4+**: only after **Add to Home Screen**; permission from standalone PWA; pushes must be user-visible or Safari revokes ([Apple/WebKit coverage summarized](https://openpwa.net/reference/notifications/ios-safari-push/), updated 2026-10-20). Android Chrome/Firefox: tab or installed. Desktop: Chrome, Firefox, Edge, Safari. Declarative Web Push (iOS 18.4+) is optional enhancement.

**Email**: configure owner SMTP (Action Mailer / Nodemailer / etc.); no third-party required. Deliverability depends on the owner’s DNS (SPF/DKIM).

## 7. Client sees one project only

**Basecamp** ([help](https://5.basecamp-help.com/article/1082-what-clients-can-see-and-do), 2026-08-24; [working with clients](https://5.basecamp-help.com/article/1081-working-with-clients)): invite as **Client**; only projects they’re added to; **item-level visibility** (everything private by default). Clients post/comment/complete within visible items; cannot create projects, manage people/tools, or see Hill Charts / visibility badges. Outside collaborators see full project content they’re on but cannot create projects.

**OSS**: Vikunja — share user/team or **link share** (Read / Read&Write / Admin, optional password) without an account ([vikunja.io/help/sharing-and-teams](https://vikunja.io/help/sharing-and-teams/)). Kanboard — public read-only board URL with random key ([docs.kanboard.org sharing](https://docs.kanboard.org/ru/v1/user/sharing-projects/)). WeKan/Planka — board membership; no Basecamp-style per-item client veil in the same form (Not verified for Planka Pro guest UX beyond board invites).

## 8. Stack facts

- **Rails**: latest stable **8.1.4.1** (released 2026-11-04 per [rubyonrails.org/releases](https://www.rubyonrails.org/releases)); series 8.1.0 dated 2026-10-22. Security support for 8.1 through ~2026-10-10→2027-10-10 per maintenance trackers citing Rails policy.
- **Phoenix**: **1.8.17** (2026-11-20) ([GitHub tags](https://github.com/phoenixframework/phoenix/tags)); 1.8.0 released 2025-08-05.
- **Go**: stable **go1.27.4** (and go1.26.11) per [go.dev/dl](https://go.dev/dl/?mode=json) / [VERSION](https://go.dev/VERSION?m=text) (2026-11-02 timestamp on VERSION).

**Rails notes/attachments**: Action Text (Trix) + Active Storage; install creates `action_text_rich_texts` and Active Storage tables ([guides.rubyonrails.org/action_text_overview](https://guides.rubyonrails.org/action_text_overview.html)). Disk service stores files under a local `root` path ([Active Storage Overview](https://guides.rubyonrails.org/active_storage_overview.html)) — fits SQLite + single Docker volume; no cloud required. SQLite holds metadata; blobs on disk.

## What this means for the plan

- Price pressure is real: Free is one project / three people; many concurrent client projects push Freelancer→Pro caps quickly ([basecamp.com/pricing](https://basecamp.com/pricing)).
- Do not fork Fizzy into MIT; build fresh. Prefer MIT (Kanboard/WeKan/Kaneo patterns) or write original AGPL-free code.
- Ship first-class **Agent** users + app-served MCP (mirror Basecamp/Linear); assign-to-agent should enqueue work, not only expose tools.
- Import path: Basecamp API (OAuth/PAT) over HTML export; HTML is archive-only ([export help](https://5.basecamp-help.com/article/1139-export-your-basecamp-data)).
- Stack fit: Rails 8.1 + Hotwire + SQLite + Active Storage Disk matches Docker-on-one-box; SortableJS + Turbo Streams for boards.
- Notifications: VAPID Web Push + owner SMTP; document iOS Home Screen requirement.
- Guests: project-scoped roles plus optional per-item visibility (Basecamp’s client model) beats link-only shares for client work.
- Keep scope below Plane/OpenProject: boards, to-dos, messages/notes + comments, agents, guests — skip Gantt/portfolio/enterprise SSO for v1.
