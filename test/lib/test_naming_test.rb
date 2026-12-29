require "test_helper"

class TestNamingTest < ActiveSupport::TestCase
  test "server tests are named for behaviour instead of review batches" do
    files = Dir.glob("test/{controllers,integration,jobs,lib,mailers,models}/**/*_test.rb", base: Rails.root)
    batches = files.grep(%r{[/_](review|round|p0|polish)\d*_test\.rb\z}i)
    assert_empty batches - [ "test/integration/card_and_kanban_polish_test.rb" ]

    files.each do |file|
      Rails.root.join(file).each_line.with_index(1) do |line, number|
        flunk "#{file}:#{number} starts with a review ID" if line.match?(/^\s*test ["'][BD]\d+(?:[, &]+[BD]\d+)*:/)
      end
    end
  end
end
