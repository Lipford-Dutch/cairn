# Links into the documentation site, built from docs/ (mkdocs.yml). An install
# that hosts its own copy sets CAIRN_DOCS_URL.
module DocsHelper
  DOCS_URL = "https://lipford-dutch.github.io/cairn/".freeze

  # The address of a page of the docs, named as its file is: "STARTING-AGENT-WORK".
  def docs_url(page = nil)
    base = ENV["CAIRN_DOCS_URL"].presence || DOCS_URL
    base = "#{base}/" unless base.end_with?("/")
    page ? "#{base}#{page}/" : base
  end
end
