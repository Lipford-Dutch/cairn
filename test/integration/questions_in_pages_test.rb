require "test_helper"

# The desktop app's window on macOS shows none of the browser's own boxes:
# alert shows nothing, confirm says no and prompt gives nothing. Pages ask
# with data-turbo-confirm, which app/javascript/confirm.js shows in a dialog.
class QuestionsInPagesTest < ActiveSupport::TestCase
  BROWSER_BOX = /
    \b(?:window|self|globalThis|top|parent)\s*(?:\?\.|\.|\[\s*["'])\s*(?:confirm|alert|prompt)\b |
    (?<![\w$.\-])(?:confirm|alert|prompt)\s*\(
  /x

  test "it knows the browser's boxes from Cairn's own words" do
    [ "confirm('Sure?')", "if (!window.confirm(text)) return", "window.alert", "self['prompt'](x)", "onclick=\"alert(1)\"", "globalThis?.confirm" ].each do |code|
      assert_match BROWSER_BOX, code
    end
    [ "Turbo.config.forms.confirm = ask", "data-turbo-confirm", "flash[:alert]", "this.confirm(x)", "mcp-prompt(" ].each do |code|
      assert_no_match BROWSER_BOX, code
    end
  end

  test "no page or script uses the browser's own boxes" do
    lexxy = Gem.loaded_specs.fetch("lexxy").full_gem_path
    files = Dir[Rails.root.join("{app/javascript,vendor/javascript}/**/*.js"), Rails.root.join("app/{views,helpers}/**/*.{erb,rb,js}"),
      Rails.root.join("public/**/*.{html,js}").to_s, Rails.root.join("desktop/ui/**/*.{html,js}"), "#{lexxy}/app/assets/javascript/lexxy.min.js"]
      .reject { |file| file.start_with?(Rails.public_path.join("assets").to_s) }
    assert_operator files.size, :>, 200

    found = files.flat_map do |file|
      File.readlines(file).each_with_index.filter_map { |line, i| "#{file}:#{i + 1}" if line.match?(BROWSER_BOX) }
    end
    assert_empty found
  end

  # A link is not a form, so nothing would ask for it.
  test "every question is on a form or its button" do
    questions = 0
    Dir[Rails.root.join("app/views/**/*.erb")].each do |file|
      source = File.read(file)
      assert_no_match(/data-confirm|data: \{ confirm:/, source, file)
      source.scan(/turbo[_-]confirm/) do
        questions += 1
        helper = $~.pre_match.rpartition("<%=").last
        assert_match(/\A\s*(button_to|form\.submit|form\.button|form_with)\b/, helper, "#{file}: a question on something that is not sent as a form")
      end
    end
    assert_operator questions, :>=, 47
  end
end
