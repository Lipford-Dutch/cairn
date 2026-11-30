# A fake push service and a fake mail server for scripts/accept.sh (M10), so
# the live checks see what Cairn sends without anything leaving the machine.
#
#   ruby scripts/fake_services.rb LOG PORTS [name=status ...]
#
# Writes "PUSH_PORT SMTP_PORT" to PORTS once both listen, then a line to LOG
# for each push ("push /push/NAME STATUS") and each email ("mail TO SUBJECT").
# name=status makes the push service answer that status for /push/NAME (410
# for a subscription that has expired). Runs until it is killed.
require_relative "../test/test_helpers/fake_push_service"
require_relative "../test/test_helpers/fake_smtp_server"

log_path, ports_path, *answers = ARGV
log = File.open(log_path, "a")
log.sync = true
lock = Mutex.new
write = ->(line) { lock.synchronize { log.puts(line) } }

push = FakePushService.start
answers.each do |answer|
  name, status = answer.split("=", 2)
  push.answer(name, Integer(status))
end
push.on_request { |request, status| write.call("push #{request.path} #{status}") }

smtp = FakeSmtpServer.start
smtp.on_message do |message|
  subject = message.data[/^Subject: (.*)$/, 1].to_s.strip
  write.call("mail #{message.to.join(",")} #{subject}")
end

File.write(ports_path, "#{push.port} #{smtp.port}\n")
sleep
