require "rails_helper"

RSpec.describe Camara::Patiently do
  before { allow(described_class).to receive(:sleep) }

  it "returns the block's value" do
    expect(described_class.call { :ok }).to eq(:ok)
  end

  it "sleeps for the advised time and retries when throttled" do
    calls = 0
    result = described_class.call do
      calls += 1
      raise Camara::Throttled.new(0.5) if calls < 3
      :done
    end

    expect(result).to eq(:done)
    expect(described_class).to have_received(:sleep).with(0.55).twice
  end

  it "gives up eventually rather than looping forever" do
    expect { described_class.call { raise Camara::Throttled.new(0.1) } }.to raise_error(Camara::Throttled)
  end

  it "fails fast instead of sleeping through an open circuit breaker" do
    expect { described_class.call { raise Camara::CircuitOpen.new(300) } }.to raise_error(Camara::CircuitOpen)
    expect(described_class).not_to have_received(:sleep)
  end

  it "does not swallow other errors" do
    expect { described_class.call { raise Camara::Error, "boom" } }.to raise_error(Camara::Error)
  end
end
