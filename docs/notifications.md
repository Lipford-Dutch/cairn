# Installing pmb and turning on notifications

pmb is a web app you can install to a phone's home screen or a computer's
dock, and it can tell you, by push and by email, when a card, step or to-do
is given to you, when someone @mentions you, when someone comments on
something you are assigned to or wrote, and when work you asked an agent for
finishes or fails (cancelled work tells no one). It never tells you about what
you did yourself, and never about anything you can no longer see. Agents are
never sent notifications. Choose push, email or neither for each of these on your
**Notifications** page (your name at the top, then Notifications).

Push needs pmb served over https at a real address, which is how M12's tunnel
serves it; it works on `localhost` too, for trying it on one computer.

## For whoever runs the install

- **Push** works with no setup: pmb makes its own VAPID keys the first time
  they are needed and keeps them in the data folder as `vapid.json`. Back that
  file up with the database; if it is lost, everyone has to turn push on again
  on each device.
- Set `PMB_URL` to the install's https address (for example
  `https://pmb.example.org`). Push services are told it as the contact for the
  install (Apple refuses `localhost`), and email links use it.
- **Email** is off until a mail server is set, then sent in the background:

  | Variable | Meaning |
  |---|---|
  | `PMB_SMTP_HOST` | The mail server. Unset, email is off. |
  | `PMB_SMTP_PORT` | Default 587 (465 with `PMB_SMTP_TLS=tls`). |
  | `PMB_SMTP_USERNAME`, `PMB_SMTP_PASSWORD` | When the server wants a login. |
  | `PMB_SMTP_FROM` | The sender, for example `pmb@example.org`. |
  | `PMB_SMTP_TLS` | `starttls` (default), `tls` (implicit TLS) or `none`. |

  Several notifications for one person within two minutes arrive as one email.

## iPhone and iPad (iOS 16.4 or later)

Safari only lets an installed web app ask for push.

1. Open pmb in **Safari** and sign in.
2. Tap **Share**, then **Add to Home Screen**, then **Add**.
3. Open pmb from the new Home Screen icon, sign in again if asked.
4. Go to your name, then **Notifications**, and tap **Turn on push for this
   device**. Tap **Allow** when iOS asks.
5. Tap **Send a test**. A notification arrives; tapping it opens pmb.

If nothing arrives, check Settings > Notifications > pmb, and that Focus is
not hiding it.

## Android (Chrome)

1. Open pmb in **Chrome** and sign in.
2. Tap the menu (three dots), then **Add to Home screen** or **Install app**.
   Push also works without installing.
3. In pmb, go to your name, then **Notifications**, and tap **Turn on push for
   this device**. Allow notifications when Chrome asks.
4. Tap **Send a test**. Tapping the notification opens pmb.

If notifications were blocked earlier, allow them again under Chrome's site
settings for pmb (the lock icon in the address bar, then Permissions).

## Desktop (Chrome, Edge, Firefox, Safari)

1. Open pmb and sign in. To install it in Chrome or Edge, use the install icon
   at the end of the address bar; in Safari on a Mac, File > Add to Dock.
   Push works without installing.
2. Go to your name, then **Notifications**, and click **Turn on push for this
   device**. Allow notifications when the browser asks.
3. Click **Send a test**. Clicking the notification brings pmb forward on the
   item, or opens it.

On a Mac, the browser itself must be allowed to show notifications (System
Settings > Notifications).

## Devices

Every browser where you turned push on is listed on the Notifications page,
with the one you are using marked. **Remove** stops push to it. Signing out on a
device stops push to it as well; turn it on again after signing back in.
