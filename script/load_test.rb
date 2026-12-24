#!/usr/bin/env ruby
# A small closed-loop load test for one or more pages, to compare before and after a change (docs/performance.md).
#
#   script/load_test.rb --base http://127.0.0.1:3100 --paths /deputados/118,/deputados/5 --levels 1,3,6,12 \
#                       --seconds 20 [--pid PUMA_PID]
#
# For each concurrency level, that many threads request the paths in turn over their own keep-alive connection, as
# fast as the server answers, for --seconds. It prints requests/s, latency percentiles, the statuses seen and, with
# --pid, the share of one CPU core the server used. Each request carries a different X-Forwarded-For (from a range
# Rails does not trust as a proxy), so the per-IP rate limit does not turn the test into a wall of 429s.
#
# Run it against a production-mode server on this machine, never against the real site.
require "net/http"
require "optparse"
require "etc"

options = { base: "http://127.0.0.1:3100", paths: [ "/" ], levels: [ 1, 3, 6 ], seconds: 15, warmup: 3, pid: nil }
OptionParser.new do |o|
  o.on("--base URL") { |v| options[:base] = v }
  o.on("--paths LIST", "comma separated paths, or @file with one path per line") do |v|
    options[:paths] = v.start_with?("@") ? File.readlines(v[1..], chomp: true).reject(&:empty?) : v.split(",")
  end
  o.on("--levels LIST", "concurrency levels, e.g. 1,3,6") { |v| options[:levels] = v.split(",").map(&:to_i) }
  o.on("--seconds N", Integer) { |v| options[:seconds] = v }
  o.on("--pid PID", Integer, "server process, to report its CPU use") { |v| options[:pid] = v }
end.parse!

uri = URI(options[:base])
abort "refusing to load test #{uri.host}: only this machine" unless %w[127.0.0.1 localhost ::1].include?(uri.host)

def percentile(sorted, fraction) = sorted[[ (sorted.size * fraction).ceil - 1, 0 ].max]

def cpu_seconds(pid)
  return unless pid

  fields = File.read("/proc/#{pid}/stat").split(")").last.split
  (fields[11].to_i + fields[12].to_i).to_f / Etc.sysconf(Etc::SC_CLK_TCK)
rescue Errno::ENOENT
  nil
end

def fake_ip = "198.18.#{rand(256)}.#{rand(1..254)}" # benchmarking range: not a proxy Rails would skip

# One worker: request paths in turn until `stop_at`, returning [[seconds, status], ...].
def worker(uri, paths, stop_at, offset)
  results = []
  http = Net::HTTP.new(uri.host, uri.port)
  http.keep_alive_timeout = 30
  http.start
  index = offset
  while Process.clock_gettime(Process::CLOCK_MONOTONIC) < stop_at
    request = Net::HTTP::Get.new(paths[index % paths.size], "X-Forwarded-For" => fake_ip, "Accept-Language" => "pt-BR")
    index += 1
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status = begin
      response = http.request(request)
      response.body
      response.code
    rescue StandardError => e
      http.finish if http.started?
      http.start
      e.class.name
    end
    results << [ Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, status ]
  end
  http.finish
  results
end

def run(uri, paths, threads, seconds)
  stop_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
  Array.new(threads) { |i| Thread.new { worker(uri, paths, stop_at, i * 7) } }.flat_map(&:value)
end

puts "paths: #{options[:paths].size} (#{options[:paths].first(3).join(', ')}#{', ...' if options[:paths].size > 3})"
run(uri, options[:paths], 2, options[:warmup]) # loads code paths and caches

puts format("%-6s %9s %8s %8s %8s %8s %6s  %s", "conc", "req/s", "p50 ms", "p95 ms", "p99 ms", "max ms", "cpu%",
"statuses")
options[:levels].each do |level|
  cpu_before = cpu_seconds(options[:pid])
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  results = run(uri, options[:paths], level, options[:seconds])
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  cpu = (cpu_seconds(options[:pid]) - cpu_before) / elapsed * 100 if cpu_before
  times = results.map(&:first).sort.map { |s| s * 1000 }
  statuses = results.map(&:last).tally.sort.map { |status, n| "#{status}x#{n}" }.join(" ")
  puts format("%-6d %9.1f %8.1f %8.1f %8.1f %8.1f %6s  %s", level, results.size / elapsed, percentile(times, 0.5),
              percentile(times, 0.95), percentile(times, 0.99), times.last, cpu ? cpu.round : "-", statuses)
end
