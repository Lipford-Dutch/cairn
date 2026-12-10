module Cairn
  # One thing a member can do through a token, declared once in the catalog
  # (Cairn::Operations). The HTTP API's routes, the MCP tools, the OpenAPI
  # document and SKILL.md are all made from it, so they cannot disagree.
  # Running it checks the token's scope and, when the caller says which
  # version it read, that the record has not changed since; everything else
  # (what is allowed, what is found, what is valid) is Cairn::AgentApi's and
  # the models' to check, for the member acting.
  class Operation
    # The record was changed after the caller read it.
    class Changed < StandardError
      attr_reader :lock_version

      def initialize(lock_version)
        @lock_version = lock_version
        super("it was changed since you read it; read it again, then make your change")
      end
    end

    Route = ::Data.define(:verb, :path, :defaults)

    attr_reader :name, :description, :scope, :params, :routes, :tool, :returns, :covers, :versioned, :aliases

    # params     { name: JSON Schema, with required: true where it must be given }
    # routes     [ [ "POST", "boards/:board_id/cards", { fixed params } ], ... ] under /api; none for MCP alone
    # tool       the MCP tool it is part of: its own name by default, another
    #            tool's name to be one of its actions, or nil for HTTP alone
    # covers     the web write routes it matches ("boards#create"), for the parity test
    # versioned  [ type, id param ] of the record a lock_version is checked against
    # aliases    { name: other } for a parameter the HTTP API calls something else
    def initialize(name, description, scope: "write", params: {}, routes: [], tool: name, returns: nil, covers: [],
        versioned: nil, aliases: {}, destructive: false, idempotent: false, &run)
      @name, @description, @scope, @tool, @returns, @covers = name, description, scope.to_s, tool, returns, covers
      @versioned, @aliases, @destructive, @idempotent = versioned, aliases, destructive, idempotent
      @params = versioned ? params.merge(lock_version: Catalog::LOCK_VERSION) : params
      @routes = routes.map { |verb, path, defaults| Route.new(verb: verb, path: path, defaults: defaults || {}) }
      @run = run || ->(api, **arguments) { api.public_send(name, **arguments) }
    end

    def reads?
      scope == "read"
    end

    # Does a POST to it make something new (201), or act on what is there (200)?
    def creates?
      name.start_with?("create_", "add_", "upload_", "link_") || name.in?(%w[ answer_check_in start_work ])
    end

    def destructive?
      @destructive
    end

    def idempotent?
      reads? || @idempotent
    end

    def required
      params.filter_map { |name, schema| name if schema[:required] }
    end

    # The params as JSON Schema properties.
    def properties(only: params.keys)
      params.slice(*only).transform_values { |schema| schema.except(:required) }
    end

    # What a member calls it by: "create_todo_list" is "Create todo list".
    def title
      name.humanize
    end

    # Runs it for the member the api acts for and returns plain data.
    def call(api, lock_version: nil, **arguments)
      api.allow!(scope)
      missing = required.reject { |name| arguments.key?(name) && !arguments[name].nil? }
      raise AgentApi::Invalid, "#{missing.join(", ")} #{missing.one? ? "is" : "are"} required" if missing.any?
      return @run.call(api, **arguments) if lock_version.nil? || versioned.nil?

      unchanged_since!(api, lock_version, arguments) { @run.call(api, **arguments) }
    end

    private
      # SQLite takes its write lock as the transaction begins, so nothing
      # changes the record between the look and the change.
      def unchanged_since!(api, lock_version, arguments)
        wanted = AgentApi::Input.integer("lock_version", lock_version, cap: 2**62)
        type, param = versioned
        ActiveRecord::Base.transaction do
          current = AgentApi::Shapes.lock_version(api.find(type, arguments[param]))
          raise Changed.new(current) unless current == wanted

          yield
        end
      end
  end
end
