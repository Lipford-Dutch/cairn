# People and accounts

Cairn has one **owner**, who brings people in and looks after the install.
Everyone else is a **member**. Every member can update their own profile and password.
The owner manages invitations and other people's accounts.

![The Members page: everyone who can sign in, their agents, and the invitation form](../images/guide/members.png)

## To change your picture or status

Open the account menu and choose **Profile**. Under **Change your picture**,
choose a file. You can also change **Your name**, **Title**, **Location**
and **Current status**. Choose **Save profile**. To go back to initials,
choose **Remove picture and show initials**.

To change a password you know, enter your **Current password** under
**Password**, type the new one twice and choose **Change password**.

## To invite someone

Open **Members** from the account menu. Under **Invitations**:

- **Project (optional)** and **Role**: add them straight to a project, as a
  team member or a client. A client invitation must name its project.
- **Their email (optional)**: the link then works for that address only, and
  the join form has it filled in and fixed.

**Make an invitation link** and send it. A link works once and expires after
7 days. Open links are listed below the form with **Copy link** and, in their
`•••` menu, **Revoke**. A link to a project that has since been deleted shows
"Project gone".

## To change an email address

Your own: on **Profile**, enter the new **Email address** and your password,
then **Change email**. The owner can change anyone's from **Members**: **Change
email or make owner** beside the name, then **Save email**. Changing an
address signs that person out everywhere else, and a password reset link sent
to the old address stops working.

## To remove someone, and to restore them

**Remove**, in the `•••` menu beside a name on **Members**, signs the person
out and stops them signing in. Their agents, tokens, calendar links and public
links are turned off.

Removed people are listed under **Removed** on the same page. **Restore** lets
one sign in again with their old password and puts them back on their
projects; their agents and links stay off. Someone who tries to join again
with a removed person's email is told to ask the owner to restore them. On
the server, `bin/cairn user restore --email EMAIL` does the same.

## To hand over ownership

Open **Change email or make owner** beside the person who should own Cairn.
Under **Hand over ownership**, enter your current password and **Make … the
owner**. You become a member, on every project as a team member. Only the
owner invites people, opens **Admin** and can hand ownership back.

On the server, `bin/cairn user owner --email EMAIL` does the same.

## To reset a forgotten password

In Local Workspace, choose [**Workspace → Reset local owner password…**](../DESKTOP.md#resetting-the-local-owner-password)
from the desktop app's menu bar.

On a server with email set up, choose **Forgot password?** on the sign-in
page. Enter your email address and choose **Send reset link**. The email's link opens **Choose a new password**; enter it
twice and **Save new password**. Every session is signed out.

This needs a mail server set up for the install ([Deploying](../DEPLOY.md)).
Without one, whoever runs Cairn sets a password on the server with
`bin/cairn user passwd --email EMAIL`.
