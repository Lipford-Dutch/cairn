module Cairn
  module Operations
    # The HTTP API as an OpenAPI 3.1 document, made from the catalog.
    module OpenApi
      extend self

      ERRORS = { "401" => "No working token", "403" => "Not allowed", "404" => "Not found, or not yours to see",
        "422" => "Refused, with why", "429" => "Too many requests; wait a minute" }.freeze

      def document(base_url:)
        { openapi: "3.1.0",
          info: { title: "Cairn", version: Cairn::VERSION, description: "Cairn's HTTP API, for agents and personal access tokens." },
          servers: [ { url: "#{base_url}/api" } ],
          security: [ { bearer: [] } ],
          paths: paths,
          components: {
            securitySchemes: { bearer: { type: "http", scheme: "bearer" } },
            schemas: Schemas::ALL.transform_keys { |name| name.to_s.camelize }.merge(Error: error)
          } }
      end

      private
        def paths
          found = Hash.new { |hash, key| hash[key] = {} }
          Operations.all.each do |operation|
            operation.routes.each { |route| found["/#{template(route.path)}"][route.verb.downcase] = describe(operation, route) }
          end
          found["/files/{id}/download"]["get"] = download
          found
        end

        def template(path)
          path.gsub(/:([a-z_]+)/, '{\1}')
        end

        def describe(operation, route)
          in_path = route.path.scan(/:([a-z_]+)/).flatten.map(&:to_sym)
          rest = operation.params.keys - in_path - route.defaults.keys
          parameters = in_path.map { |name| parameter(name, operation.properties[name] || { type: "integer" }, "path", true) }
          in_query = route.verb.in?(%w[ GET DELETE ])
          if in_query
            parameters += rest.map { |name| parameter(sent_as(operation, name), operation.properties[name], "query", operation.required.include?(name)) }
          else
            parameters << idempotency_key
          end
          parameters << if_match if operation.versioned
          { operationId: [ (route.defaults[:remove] ? "un#{operation.name}" : operation.name), *route.defaults[:type] ].join("_"), summary: operation.title, description: operation.description,
            "x-cairn-scope": operation.scope, tags: [ in_path.any? || route.path.include?("/") ? route.path.split("/").first : route.path ],
            parameters: parameters, requestBody: (body(operation, rest) unless in_query || rest.empty?),
            responses: responses(operation, route) }.compact
        end

        def sent_as(operation, name)
          operation.aliases.fetch(name, name)
        end

        def parameter(name, schema, where, required)
          { name: name.to_s, in: where, required: required, description: schema[:description], schema: schema.except(:description) }.compact
        end

        def idempotency_key
          { name: "Idempotency-Key", in: "header", required: false, schema: { type: "string", maxLength: IdempotencyKey::MAX_LENGTH },
            description: "Sent again within a day, the request is answered as before and not done twice" }
        end

        def if_match
          { name: "If-Match", in: "header", required: false, schema: { type: "string" },
            description: "The ETag you read; the change is refused with 412 if it was changed since" }
        end

        def body(operation, names)
          schema = { type: "object", properties: operation.properties(only: names), required: (operation.required & names).map(&:to_s).presence }.compact
          kind = operation.params.key?(:files) ? "multipart/form-data" : "application/json"
          { required: schema.key?(:required), content: { kind => { schema: schema } } }
        end

        def responses(operation, route)
          status = route.verb == "POST" && operation.creates? ? "201" : "200"
          schema = { "$ref": "#/components/schemas/#{(operation.returns || :object).to_s.camelize}" }
          { status => { description: "Done", content: { "application/json" => { schema: schema } } } }
            .merge(ERRORS.transform_values { |why| { description: why, content: { "application/json" => { schema: { "$ref": "#/components/schemas/Error" } } } } })
        end

        def error
          { type: "object", properties: { error: { type: "string" } }, required: %w[ error ] }
        end

        def download
          { operationId: "download_file", summary: "Download file", description: "The bytes of a file in Docs & Files.", "x-cairn-scope": "read",
            tags: [ "files" ], parameters: [ parameter("id", { type: "integer", description: "The file's id" }, "path", true) ],
            responses: { "200" => { description: "The file", content: { "application/octet-stream" => {} } } }
              .merge(ERRORS.slice("401", "404").transform_values { |why| { description: why } }) }
        end
    end
  end
end
