# Raised by a model when the member acting may not do what was asked. The web
# UI answers 403; the HTTP API and MCP endpoint (M8) will do the same.
class NotAllowed < StandardError; end
