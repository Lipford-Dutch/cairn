# The command palette (v0.2): ⌘K, Ctrl+K or "/" from any page. Drawn from
# config/routes.rb. It names no project: CommandPalette offers only what
# Access lets the member signed in see.
get "jump" => "command_palette#show", as: :command_palette
