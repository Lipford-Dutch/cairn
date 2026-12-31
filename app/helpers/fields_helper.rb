# A browser that loads a page again, on Back or in a tab opened again, puts the
# old values back in its fields: over what someone else has changed since, and
# whoever typed them. So every form and every field says no to that, unless it
# names something a password manager fills in. Both say it, because browsers
# differ in which they ask. A field written as plain HTML has to say it itself.
module FieldsHelper
  OFF = { autocomplete: "off" }.freeze

  class FormBuilder < ActionView::Helpers::FormBuilder
    %i[ text_field email_field url_field search_field number_field date_field datetime_local_field password_field text_area check_box ].each do |field|
      define_method(field) { |method, options = {}, *rest| super(method, OFF.merge(options), *rest) }
    end

    def radio_button(method, value, options = {}) = super(method, value, OFF.merge(options))

    def select(method, choices = nil, options = {}, html_options = {}, &) = super(method, choices, options, OFF.merge(html_options), &)

    def collection_select(method, collection, value_method, text_method, options = {}, html_options = {})
      super(method, collection, value_method, text_method, options, OFF.merge(html_options))
    end

    def collection_check_boxes(method, collection, value_method, text_method, options = {}, html_options = {}, &)
      super(method, collection, value_method, text_method, options, OFF.merge(html_options), &)
    end
  end

  def form_with(html: {}, **, &) = super(html: OFF.merge(html), **, &)

  def text_field_tag(name, value = nil, options = {}) = super(name, value, OFF.merge(options))
  def url_field_tag(name, value = nil, options = {}) = super(name, value, OFF.merge(options))
  def check_box_tag(name, *args, **options) = super(name, *args, OFF.merge(options))
  def select_tag(name, option_tags = nil, options = {}) = super(name, option_tags, OFF.merge(options))
end
