require "test_helper"

# A class the stylesheets style but nothing puts on a page is dead CSS.
class StylesheetClassesTest < ActiveSupport::TestCase
  # Put on the page by Rails, SortableJS and the lexxy gem.
  LIBRARY_CLASSES = /\A(field_with_errors|sortable-(chosen|drag|ghost)|node--selected|lexxy-.+)\z/
  COMMENTS = {
    ".erb" => /<%#.*?%>/m, ".rb" => /^\s*#.*$/, ".js" => %r{^\s*//.*$}, ".css" => %r{/\*.*?\*/}m
  }.freeze

  test "every class in the stylesheets is used by a view, a helper or a script" do
    markup = source("app/{views,helpers,javascript}/**/*.{erb,rb,js}")
    names = markup.scan(/[A-Za-z_][\w-]*/).to_set
    # "vote-btn--<%= choice %>" and "gh-chip--#{state}" use every class that starts so.
    prefixes = markup.scan(/([A-Za-z_][\w-]*-)(?=<%=|\#{|\$\{)/).flatten.uniq

    unused = styled_classes.reject do |name|
      names.include?(name) || name.match?(LIBRARY_CLASSES) || name.start_with?(*prefixes)
    end
    assert_empty unused, "Dead CSS: nothing puts these classes on a page. Delete their rules."
  end

  private
    def styled_classes
      source("app/assets/stylesheets/*.css").gsub(/\{[^{}]*\}/, "{}").scan(/\.([A-Za-z_][\w-]*)/).flatten.uniq.sort
    end

    def source(files)
      Rails.root.glob(files).map { |file| file.read.gsub(COMMENTS.fetch(file.extname), "") }.join("\n")
    end
end
