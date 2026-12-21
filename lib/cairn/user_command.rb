require "io/console"

# `bin/cairn user add|list|passwd|restore|owner`: accounts on a headless install. The first
# person added is the owner, as on the first web visit. Passwords are read from
# the terminal without echo, or as one line from stdin when it is not a terminal,
# so they never appear in the process list or shell history.
module Cairn
  class UserCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn user add --name NAME --email EMAIL   Add a person (the first is the owner)
        bin/cairn user list                            List members
        bin/cairn user passwd --email EMAIL            Set a person's password
        bin/cairn user restore --email EMAIL           Let a removed person sign in again
        bin/cairn user owner --email EMAIL             Make this person the owner (the owner now becomes a member)
    TEXT

    def initialize(argv, stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @argv, @stdin, @stdout, @stderr = argv.dup, stdin, stdout, stderr
    end

    # Returns the exit status.
    def run
      case @argv.shift
      when "add" then add
      when "list" then list
      when "passwd" then passwd
      when "restore" then restore
      when "owner" then owner
      else usage_error
      end
    rescue ActiveRecord::RecordInvalid => e
      fail e.record.errors.full_messages.to_sentence
    rescue NotAllowed => e
      fail e.message
    end

    private
      def add
        name, email = option("--name"), option("--email")
        return usage_error unless name && email

        member = Member.add!(name: name, email_address: email, **read_password)
        @stdout.puts "Added #{member.name} <#{member.email_address}>#{" as the owner" if member.owner?}"
        0
      end

      def list
        Member.by_name.each do |m|
          flags = [ ("owner" if m.owner?), ("removed" if m.removed_at) ].compact.join(", ")
          @stdout.puts [ m.id, m.name, m.email_address, flags.presence ].compact.join("\t")
        end
        0
      end

      def passwd
        email = option("--email")
        return usage_error unless email

        member = Member.find_by(email_address: email.strip.downcase)
        return fail("no member with email #{email}") unless member

        password = read_password
        return fail("Password can't be blank") if password[:password].blank?

        member.update!(password)
        member.sessions.destroy_all
        @stdout.puts "Password set for #{member.email_address}"
        0
      end

      # Restored by the owner, as on the Members page.
      def restore
        email = option("--email")
        return usage_error unless email

        member = Member.person.find_by(email_address: email.strip.downcase)
        return fail("no person with email #{email}") unless member
        return fail("#{member.email_address} is not removed") if member.active?

        owner = Member.active.find_by(owner: true)
        return fail("Cairn has no owner to restore people") unless owner

        member.restore!(by: owner)
        @stdout.puts "Restored #{member.name} <#{member.email_address}>; they can sign in again"
        0
      end

      # Hands ownership over, as the owner does on the Members page. No
      # password is asked: whoever runs this already holds the server.
      def owner
        email = option("--email")
        return usage_error unless email

        member = Member.person.find_by(email_address: email.strip.downcase)
        return fail("no person with email #{email}") unless member
        return fail("#{member.email_address} is already the owner") if member.owner?

        owner = Member.find_by(owner: true)
        return fail("Cairn has no owner yet; add one with bin/cairn user add") unless owner

        Member.hand_over_ownership!(from: owner, to: member)
        @stdout.puts "#{member.name} <#{member.email_address}> is now the owner; #{owner.name} is a member"
        0
      end

      def option(flag)
        index = @argv.index(flag)
        @argv[index + 1] if index
      end

      def read_password
        if @stdin.tty?
          password = @stdin.getpass("Password: ")
          { password: password, password_confirmation: @stdin.getpass("Password again: ") }
        else
          password = @stdin.gets.to_s.chomp
          { password: password, password_confirmation: password }
        end
      end

      def fail(message)
        @stderr.puts "cairn: #{message}"
        1
      end

      def usage_error
        @stderr.puts USAGE
        2
      end
  end
end
