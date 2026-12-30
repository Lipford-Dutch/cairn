# GitHub and webhooks

Open a project you can change. Choose **•••** beside **Edit**, then
**Integrations**. Use **GitHub** to bring updates into a card. Use
**Webhooks** to tell another app about changes in the project.

## To follow a pull request or issue

1. Open a card and find **GitHub**. Paste the full address of a GitHub
   pull request or issue and choose **Link**. You can now open it from
   the card. **Remove link** takes it off the card.
2. For automatic updates, go to the project's **Integrations** page.
   Under **GitHub**, enter the **Repository** as `owner/name` and choose
   **Save**.
3. Ask whoever manages the repository's webhooks to add one with the
   **Payload URL** shown in Cairn. Use `application/json` and select
   **Pull requests**, **Issues**, **Check suites** and **Statuses**.
   Choose **Make a secret** in Cairn and copy the value straight into
   the webhook's **Secret** field before saving it. Cairn shows it once.
4. When the next update arrives, reopen the card. For example, after
   someone changes the title of a linked issue, look for the new title
   under **GitHub**. A pull request can also show how its checks went.

By default, merging a linked pull request moves the active card to the
board's [finishing column](boards-and-cards.md#board-settings). Closing
the pull request without merging leaves the card where it is.

## To send a project update to another app

You need an address where the other app accepts signed JSON requests.
Use a test project and a receiving app you control for the first delivery.

1. Under **Webhooks**, paste the receiving app's address into **Address**.
   Under **Events**, tick `card.moved` and clear any events you do not want.
2. Choose **Add webhook**. Copy the value Cairn shows once to the receiving
   app so it can check the signature on each delivery.
3. Choose **Test ping**. Cairn queues the test. Open **Deliveries** and
   look for `webhook.ping`. Refresh if the attempt has yet to appear.
   A code from 200 to 299 means the other app accepted the request.
4. Move a test card to another column. Look for `card.moved` in
   **Deliveries**, then check the other app for the expected result.

## If a delivery fails

**Deliveries** shows the latest 50 attempts, newest first. Read the error
or status code and open **Response snippet** if present. Check the address
and make sure the receiving app is ready.

Cairn retries some failures automatically. Look for a later success with
the same delivery ID before you choose **Replay**. Replay sends the event
again with a new ID, so check the other app first to avoid doing the work
twice.

Open the webhook's **•••** menu to **Pause** it. Choose **Resume** before
testing it again. After a [restore](admin.md#what-it-shows), check which
install should send updates before resuming.
