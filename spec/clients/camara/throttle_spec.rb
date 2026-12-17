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
end
