# Applies one GitHub webhook delivery to a project's links (v0.4). The
# controller has already checked GitHub's signature with the project's secret.
#
#   GithubLink::Sync.new(project, "pull_request", payload).apply  # => links changed
#
# pull_request and issues update the title and state of links to that number
# in that repository; a merged pull request completes its card. check_suite
# and status set whether a pull request's checks pass, matched by the pull
# requests GitHub names or by the commit at the head of the pull request.
class GithubLink::Sync
  CHECK_PASSING = %w[ success neutral skipped ].freeze
  CHECK_FAILING = %w[ failure timed_out cancelled action_required startup_failure stale ].freeze

  def initialize(project, event, payload)
    @project = project
    @event = event.to_s
    @payload = payload.is_a?(Hash) ? payload : {}
  end

  def apply
    case @event
    when "pull_request" then pull_request
    when "issues" then issue
    when "check_suite" then check_suite
    when "status" then status
    else []
    end
  end

  private
    def repo
      fields("repository", @payload)["full_name"].to_s
    end

    # The object under key, or none when what was sent there is something else.
    def fields(key, from)
      from[key].is_a?(Hash) ? from[key] : {}
    end

    def links_to(number)
      return GithubLink.none unless repo.present? && number.is_a?(Integer)

      @project.github_links.for_repo(repo).where(number: number)
    end

    def pull_request
      pr = @payload["pull_request"]
      return [] unless pr.is_a?(Hash)

      state = if pr["merged"] == true || pr["merged_at"].present? then "merged"
      elsif pr["state"] == "closed" then "closed"
      else "open"
      end
      changed = links_to(pr["number"]).where(kind: "pull_request").map do |link|
        link.update!(title: pr["title"].to_s.truncate(300).presence || link.title, state: state,
          head_sha: fields("head", pr)["sha"].presence || link.head_sha)
        link
      end
      changed.each(&:complete_card!) if @payload["action"] == "closed" && state == "merged"
      announce(changed)
    end

    def issue
      issue = @payload["issue"]
      return [] unless issue.is_a?(Hash)

      state = issue["state"] == "closed" ? "closed" : "open"
      announce(links_to(issue["number"]).where(kind: "issue").map do |link|
        link.update!(title: issue["title"].to_s.truncate(300).presence || link.title, state: state)
        link
      end)
    end

    def check_suite
      suite = @payload["check_suite"]
      return [] unless suite.is_a?(Hash)

      ci = suite["status"] == "completed" ? conclusion_status(suite["conclusion"]) : "pending"
      numbers = Array(suite["pull_requests"]).filter_map { |pr| pr["number"] if pr.is_a?(Hash) }
      scope = @project.github_links.for_repo(repo).where(kind: "pull_request")
      scope = numbers.any? ? scope.where(number: numbers) : scope.where(head_sha: suite["head_sha"].to_s.presence || "-")
      set_ci(repo.present? ? scope : GithubLink.none, ci)
    end

    def status
      ci = case @payload["state"]
      when "success" then "passing"
      when "failure", "error" then "failing"
      else "pending"
      end
      sha = @payload["sha"].to_s
      return [] if sha.blank? || repo.blank?

      set_ci(@project.github_links.for_repo(repo).where(kind: "pull_request", head_sha: sha), ci)
    end

    def conclusion_status(conclusion)
      return "passing" if CHECK_PASSING.include?(conclusion)
      return "failing" if CHECK_FAILING.include?(conclusion)

      "pending"
    end

    def set_ci(scope, ci)
      return [] if ci.nil?

      announce(scope.map { |link| link.tap { link.update!(ci_status: ci) } })
    end

    def announce(links)
      links.map(&:card).uniq.each { |card| card.board.announce_change }
      links
    end
end
