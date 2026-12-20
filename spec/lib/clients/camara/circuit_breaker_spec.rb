require "rails_helper"

# Uses the real Redis from the devcontainer, with a throwaway key. Delays are tiny
# (the Lua scripts read Redis's clock, so time can't be faked) and real sleeps are short.
RSpec.describe Camara::CircuitBreaker do
  let(:redis) { Camara::Throttle.default_redis }
  let(:key) { "camara:breaker:test:#{SecureRandom.hex(4)}" }
  let(:notifier) { instance_double(Proc, call: nil) }
  let(:breaker) { build_breaker }

  after { redis.del(key) }

  def build_breaker(**options)
    described_class.new(**{ base_delay: 0.1, max_delay: 0.4, alert_after: 3, key: key, redis: redis, notifier: notifier }.merge(options))
  end

  def wait_out(cooldown) = sleep(cooldown + 0.03)

  it "is closed until something fails" do
    expect { breaker.allow! }.not_to raise_error
    breaker.success
    expect { breaker.allow! }.not_to raise_error
  end

  it "opens on a failure and says how long to wait" do
    expect(breaker.failure(reason: "HTTP 503")).to eq(0.1)

    expect { breaker.allow! }.to raise_error(Camara::CircuitOpen) { |e| expect(e.retry_after).to be_between(0.001, 0.1) }
  end

  it "lets exactly one probe through once the cooldown ends" do
    breaker.failure(reason: "HTTP 503")
    wait_out(0.1)

    expect { breaker.allow! }.not_to raise_error
    expect { breaker.allow! }.to raise_error(Camara::CircuitOpen)
  end

  it "closes again when the probe succeeds, and starts over from the base delay" do
    breaker.failure(reason: "HTTP 503")
    wait_out(0.1)
    breaker.allow!
    breaker.success

    expect { 3.times { breaker.allow! } }.not_to raise_error
    expect(breaker.failure(reason: "HTTP 500")).to eq(0.1)
  end

  it "doubles the cooldown after each failed probe, up to the maximum" do
    cooldowns = 5.times.map do
      cooldown = breaker.failure(reason: "HTTP 503")
      wait_out(cooldown)
      breaker.allow!
      cooldown
    end

    expect(cooldowns).to eq([ 0.1, 0.2, 0.4, 0.4, 0.4 ])
  end

  it "waits at least as long as a 429's Retry-After, but never more than the maximum" do
    expect(breaker.failure(reason: "HTTP 429", retry_after: 0.3)).to eq(0.3)
    redis.del(key)
    expect(breaker.failure(reason: "HTTP 429", retry_after: 60)).to eq(0.4)
  end

  it "does not escalate for failures of requests that were already in flight" do
    expect(breaker.failure(reason: "HTTP 503")).to eq(0.1)
    expect(breaker.failure(reason: "HTTP 503")).to eq(0)
    wait_out(0.1)
    breaker.allow!

    expect(breaker.failure(reason: "HTTP 503")).to eq(0.2) # the second real failure, not the third
  end

  it "ignores a success that was already in flight while the circuit is open" do
    breaker.failure(reason: "HTTP 503")
    breaker.success

    expect { breaker.allow! }.to raise_error(Camara::CircuitOpen)
  end

  describe "alerting" do
    def fail_attempts(count)
      count.times do
        cooldown = breaker.failure(reason: "HTTP 503")
        wait_out(cooldown)
        breaker.allow!
      end
    end

    it "stays silent for a one-off failure that the next attempt cures" do
      fail_attempts(1)
      breaker.success

      expect(notifier).not_to have_received(:call)
    end

    it "stays silent below the threshold" do
      fail_attempts(2)
      breaker.success

      expect(notifier).not_to have_received(:call)
    end

    it "alerts once when consecutive failures reach the threshold, not on every failure after it" do
      fail_attempts(5)

      expect(notifier).to have_received(:call).once.with(hash_including(failures: 3, reason: "HTTP 503"))
    end

    it "alerts again for a later outage, once the API has recovered in between" do
      fail_attempts(3)
      breaker.success
      fail_attempts(3)

      expect(notifier).to have_received(:call).twice
    end

    it "never lets a broken notifier stop the fetching" do
      allow(notifier).to receive(:call).and_raise("sentry is down")

      expect { fail_attempts(3) }.not_to raise_error
    end
  end

  describe "when Redis is down" do
    let(:broken) { instance_double(Redis).tap { |r| allow(r).to receive(:eval).and_raise(Redis::CannotConnectError) } }
    let(:breaker) { build_breaker(redis: broken) }

    it "fails closed for allow!" do
      expect { breaker.allow! }.to raise_error(Camara::Error, /Circuit breaker unavailable/)
    end

    it "does not mask the real API error when recording the outcome" do
      expect { breaker.failure(reason: "HTTP 503") }.not_to raise_error
      expect { breaker.success }.not_to raise_error
    end
  end
end
