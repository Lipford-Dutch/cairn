require "test_helper"

# Icons and the mark render inline, hidden from assistive technology, in the text color.
class IconsHelperTest < ActionView::TestCase
  test "an icon is an inline svg that takes the text color" do
    svg = icon("ellipsis", class: "icon--lg")
    assert_match(/\A<svg class="icon icon--lg" aria-hidden="true" focusable="false"/, svg)
    assert_includes svg, %(stroke="currentColor")
  end

  test "an icon name cannot leave the icons folder" do
    assert_raises(Errno::ENOENT) { icon("../cairn-mark") }
  end

  test "the header mark takes the accent through currentColor" do
    assert_includes brand_mark, %(fill="currentColor")
    assert_not_includes brand_mark, "#7a3b69"
  end
end
