require "rails_helper"

# Uses the real Redis from the devcontainer, with a throwaway key.
RSpec.describe Camara::Throttle do
  let(:redis) { described_class.default_redis }
  let(:key) { "camara:throttle:test:#{SecureRandom.hex(4)}" }

  after { redis.del(key) }

  it "allows a burst, then tells the caller how long to wait" do
    throttle = described_class.new(rate: 2, burst: 2, key: key, redis: redis)

    expect(throttle.acquire).to eq(0)
    expect(throttle.acquire).to eq(0)
    wait = throttle.acquire
    expect(wait).to be_between(0.001, 0.5)
  end

  it "does not reserve a slot when it refuses" do
    throttle = described_class.new(rate: 1, burst: 1, key: key, redis: redis)
    throttle.acquire

    first = throttle.acquire
    second = throttle.acquire
    expect(second).to be <= first
  end

  it "allows requests again after the interval" do
    throttle = described_class.new(rate: 20, burst: 1, key: key, redis: redis)
    throttle.acquire
    sleep 0.06
    expect(throttle.acquire).to eq(0)
  end

  it "never lets concurrent callers exceed the burst" do
    throttle = described_class.new(rate: 1, burst: 3, key: key, redis: Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0")))
    results = 10.times.map { Thread.new { throttle.acquire } }.map(&:value)
    expect(results.count(0)).to eq(3)
  end

  it "fails closed with a Camara::Error when Redis is down" do
    broken = instance_double(Redis)
    allow(broken).to receive(:eval).and_raise(Redis::CannotConnectError)
    throttle = described_class.new(key: key, redis: broken)

    expect { throttle.acquire }.to raise_error(Camara::Error, /Throttle unavailable/)
  end

  describe "#reserve" do
    it "lets callers through up to the burst, then gives each its own turn in line, one interval apart" do
      throttle = described_class.new(rate: 10, burst: 1, key: key, redis: redis)

      waits = 4.times.map { throttle.reserve }

      expect(waits.map(&:last)).to all(be(true))
      expect(waits.first.first).to eq(0)
      gaps = waits.map(&:first).each_cons(2).map { |a, b| (b - a).round(2) }
      expect(gaps).to all(be_between(0.09, 0.11))
    end

    it "refuses, reserving nothing, when the line is longer than max_wait" do
      throttle = described_class.new(rate: 1, burst: 1, key: key, redis: redis)
      3.times { throttle.reserve }

      wait, reserved = throttle.reserve(max_wait: 1)
      expect([ reserved, wait ]).to match([ false, be > 1 ])
      expect(throttle.reserve(max_wait: 60).first).to be_within(0.2).of(wait) # nothing was taken by the refusal
    end

    it "never lets concurrent callers be given the same turn" do
      throttle = described_class.new(rate: 5, burst: 1, key: key, redis: Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0")))

      waits = 20.times.map { Thread.new { throttle.reserve.first } }.map(&:value).sort

      expect(waits.each_cons(2).map { |a, b| b - a }).to all(be >= 0.19)
    end
  end
end
