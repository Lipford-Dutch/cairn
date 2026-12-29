namespace :lint do
  desc "Flag new Ruby definitions without apparent callers (requires debride on PATH)"
  task :dead_code do
    require "open3"

    # Check added definitions only. Existing callbacks and ERB calls can look
    # unused to Debride. Tests do not count as production callers.
    paths = %w[ app lib config ]
    diff, status = Open3.capture2("git", "diff", "--unified=0", "--no-color", ENV.fetch("BASE", "origin/main"), "--", *paths)
    abort "Could not read the branch diff" unless status.success?

    changed = Hash.new { |hash, file| hash[file] = [] }
    file = nil
    diff.each_line do |line|
      if line =~ %r{\A\+\+\+ b/(.+)}
        file = $1
      elsif line =~ /\A@@ -[\d,]+ \+(\d+)(?:,(\d+))? @@/
        start = $1.to_i
        changed[file] << (start...start + ($2 || 1).to_i)
      end
    end

    output, status = Bundler.with_unbundled_env { Open3.capture2("debride", "--rails", "--json", *paths) }
    abort "Debride failed" unless status.success?

    suspects = JSON.parse(output).fetch("missing").flat_map do |owner, methods|
      methods.filter_map do |name, location|
        path, line = location.split(":")
        "#{owner}##{name} (#{location})" if changed[path].any? { |range| range.cover?(line.to_i) }
      end
    end
    abort "Check for callers of:\n#{suspects.join("\n")}" if suspects.any?
  end
end
