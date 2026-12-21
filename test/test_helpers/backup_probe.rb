# Run by test/lib/cairn_backup_test.rb with `bin/rails runner` against a data
# folder of its own: makes data with a stored file, backs it up while another
# thread keeps writing, changes and loses things, restores, and prints what
# came back as JSON. A subprocess because a test's transaction would hide its
# data from the backup's own connection.
require "json"

backup = ARGV.fetch(0)
owner = Member.add!(name: "Backup Owner", email_address: "backup@example.org", password: "backup-pass-1", password_confirmation: "backup-pass-1")
project = Project.start(by: owner, name: "Backed up")
board = Board.start(project: project, by: owner, name: "Board")
column_id = board.columns.first.id
card = Column.find(column_id).add_card(by: owner, title: "Before the backup")
bytes = "the plan, in bytes\n" * 500
blob = Upload.start(by: owner, filename: "plan.txt", byte_size: bytes.bytesize,
  checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
blob.upload_without_unfurling(StringIO.new(bytes))
card.comment(by: owner, body: %(<p>See the plan</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
File.write(Cairn::Data.path("vapid.json"), JSON.generate(public_key: "before", private_key: "before"))
# What posts to other apps, which a restore pauses (Link v1 SPEC §6.3).
webhook, _secret = Webhook.add(project: project, by: owner, url: "https://hooks.example.com/cairn", events: [ "card.created" ])
link = Link::Connection.create!(role: "issuer", created_by: owner, local_origin: "https://cairn.example.com", peer_app: "rapport",
  peer_version: "0.3.0", peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K", peer_origin: "https://crm.example.com",
  incoming_token_digest: Link::Credentials.digest(Link::Credentials.new_token))

writer = Thread.new do
  40.times { |i| Column.find(column_id).add_card(by: Member.find(owner.id), title: "Written during #{i}") }
end
counts = Cairn::Backup.write(backup)
writer.join

card.update_column(:title, "Changed after the backup")
Column.find(column_id).add_card(by: owner, title: "Added after the backup")
blob.service.delete(blob.key)
File.write(Cairn::Data.path("vapid.json"), JSON.generate(public_key: "after", private_key: "after"))

refused = begin
  Cairn::Restore.run(backup)
  nil
rescue Cairn::Restore::Refused => e
  e.message
end
after_refusal = Card.find(card.id).title
result = Cairn::Restore.run(backup, replace: true)
link_after_restore = Link::Connection.find(link.id).slice(:status, :status_reason, :paused_at)
webhook_after_restore = Webhook.find(webhook.id).active
webhook_paused_by_restore = Webhook.find(webhook.id).paused_by_restore_at.present?
listed_after_restore = [ Link::RestorePauses.connections.ids == [ link.id ], Link::RestorePauses.webhooks.ids == [ webhook.id ] ]
kept = Cairn::Restore.run(backup, replace: true, keep_connections: true, now: Time.now.utc + 1)
link_after_keep = Link::Connection.find(link.id).status

restored_blob = ActiveStorage::Blob.find(blob.id)
puts JSON.generate(
  counts: counts,
  refused: refused,
  title_after_refusal: after_refusal,
  safety_copy: result[:safety_copy],
  paused: result[:paused],
  link_after_restore: link_after_restore,
  webhook_after_restore: webhook_after_restore,
  webhook_paused_by_restore: webhook_paused_by_restore,
  listed_after_restore: listed_after_restore,
  kept_paused: kept[:paused],
  link_after_keep: link_after_keep,
  safety_copy_size: File.size(result[:safety_copy]),
  title: Card.find(card.id).title,
  added_after: Card.where(title: "Added after the backup").count,
  written_during: Card.where("title LIKE 'Written during%'").count,
  file: restored_blob.download == bytes,
  file_on_card: card.reload.comments.first.body.body.attachables.include?(restored_blob),
  keys: JSON.parse(File.read(Cairn::Data.path("vapid.json")))["public_key"],
  integrity: ActiveRecord::Base.connection.select_value("PRAGMA integrity_check"),
  search: Search.new(owner, "before backup").results.map { |r| r.record.title }
)
