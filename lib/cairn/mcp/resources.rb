module Cairn
  module Mcp
    # What an MCP client can read without calling a tool: cairn://workspace/skill,
    # cairn://projects, and a project, card, to-do, message or note by its id.
    # Each is read through Cairn::AgentApi, so what the member may not see is
    # not found. The skill is also a Skill, at skill://cairn/SKILL.md.
    module Resources
      JSON_TYPE = "application/json".freeze
      MARKDOWN_TYPE = "text/markdown".freeze
      SKILL_URI = "skill://cairn/SKILL.md".freeze

      # One resource's contents: the block's string, or data as JSON. A
      # refusal is answered as not found, as a tool's would be.
      def self.contents(uri, mime_type, server_context)
        found = yield server_context[:agent_api]
        text = found.is_a?(String) ? found : JSON.pretty_generate(found.as_json)
        MCP::Resource::TextContents.new(uri: uri, mime_type: mime_type, text: text)
      rescue ActiveRecord::RecordNotFound, AgentApi::Invalid, NotAllowed
        raise MCP::Server::ResourceNotFoundError.new(uri)
      end

      def self.skill(uri, description)
        MCP::Resource.define(uri: uri, name: "skill", title: "Working in Cairn", description: description, mime_type: MARKDOWN_TYPE) do |server_context:|
          Resources.contents(uri, MARKDOWN_TYPE, server_context) { |api| Skill.new(api).to_s }
        end
      end

      def self.template(uri, name, description, mime_type, &read)
        MCP::ResourceTemplate.define(uri_template: uri, name: name, description: description, mime_type: mime_type) do |id:, server_context:|
          Resources.contents(uri.sub("{id}", id), mime_type, server_context) { |api| read.call(api, id) }
        end
      end

      ALL = [
        skill("cairn://workspace/skill", "How to work in Cairn, your projects, and what your token can do."),
        skill(SKILL_URI, "The same, as an agent skill."),
        MCP::Resource.define(uri: "cairn://projects", name: "projects", title: "Projects", description: "The projects you are on.",
          mime_type: JSON_TYPE) { |server_context:| Resources.contents("cairn://projects", JSON_TYPE, server_context, &:list_projects) }
      ].freeze

      TEMPLATES = [
        template("cairn://projects/{id}/skill", "project_skill", "How to work in one project: its boards, columns, lists and people.", MARKDOWN_TYPE) { |api, id| Skill.new(api, project: api.find("project", id)).to_s },
        template("cairn://projects/{id}", "project", "One project: its boards and cards, to-do lists, messages and notes.", JSON_TYPE) { |api, id| api.read_project(id) },
        template("cairn://cards/{id}", "card", "A card, with its steps and comments.", JSON_TYPE) { |api, id| api.read_item("card", id) },
        template("cairn://todos/{id}", "todo", "A to-do, with its comments.", JSON_TYPE) { |api, id| api.read_item("todo", id) },
        template("cairn://todo_lists/{id}", "todo_list", "A to-do list with its to-dos.", JSON_TYPE) { |api, id| api.read_item("todo_list", id) },
        template("cairn://messages/{id}", "message", "A message, with its comments.", JSON_TYPE) { |api, id| api.read_item("message", id) },
        template("cairn://notes/{id}", "note", "A note, with its comments.", JSON_TYPE) { |api, id| api.read_item("note", id) }
      ].freeze

      SKILL = MCP::Skill.new(uri: SKILL_URI, frontmatter: { "name" => Skill::NAME, "description" => Skill::DESCRIPTION }, resources: MCP::Skill::DYNAMIC)
    end
  end
end
