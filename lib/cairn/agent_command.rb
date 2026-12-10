# `bin/cairn agent add|list|rotate|revoke`: agents on a headless install. The
# command runs as whoever runs the server, so it acts for the agent's owner
# when adding and for the install's owner when rotating or revoking. The token
# is printed once.
module Cairn
  class AgentCommand
    USAGE = <<~TEXT
      Usage:
        bin/cairn agent add --owner EMAIL --name NAME [--read-only]   Add an agent for a person; prints its token once
        bin/cairn agent list                                          List agents and whose they are
        bin/cairn agent rotate ID                                     Rotate an agent's token in place; prints the new token once
        bin/cairn agent revoke ID                                     Revoke an agent; its token stops working
    TEXT

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv.dup, stdout, stderr
    end

    # Returns the exit status.
    def run
      case @argv.shift
      when "add" then add
      when "list" then list
      when "rotate" then rotate
      when "revoke" then revoke
      else usage_error
      end
    rescue ActiveRecord::RecordInvalid => e
      fail e.record.errors.full_messages.to_sentence
    rescue NotAllowed => e
      fail e.message
    end

    private
      def add
        email, name = option("--owner"), option("--name")
        return usage_error unless email && name

        owner = Member.person.find_by(email_address: email.strip.downcase)
        return fail("no person with email #{email}") unless owner

        agent, token = Member.add_agent!(owner: owner, by: owner, name: name, read_only: @argv.include?("--read-only"))
        @stderr.puts "Added #{agent.display_name}#{", read-only" if @argv.include?("--read-only")}. Its token, shown this once:"
        @stdout.puts token
        0
      end

      def list
        Member.agent.includes(:owned_by, :agent_tokens).by_name.each do |agent|
          flags = [ ("read-only" if agent.agent_tokens.any? { |t| t.read_only? && !t.revoked? }), ("revoked" unless agent.active?) ]
          @stdout.puts [ agent.id, agent.name, agent.owned_by&.email_address, flags.compact.join(", ").presence ].compact.join("\t")
        end
        0
      end

      def rotate
        agent = Member.agent.find_by(id: @argv.first)
        return fail("no agent with id #{@argv.first}") unless agent

        token = agent.rotate_token!(by: Member.find_by!(owner: true))
        @stderr.puts "Rotated token for #{agent.display_name}. Its new token, shown this once:"
        @stdout.puts token
        0
      end

      def revoke
        agent = Member.agent.find_by(id: @argv.first)
        return fail("no agent with id #{@argv.first}") unless agent

        agent.revoke!(by: Member.find_by!(owner: true))
        @stdout.puts "Revoked #{agent.display_name}"
        0
      end

      def option(flag)
        index = @argv.index(flag)
        @argv[index + 1] if index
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
