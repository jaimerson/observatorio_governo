require "rails_helper"

RSpec.describe CheckDeputyPhotoJob do
  let(:client) do
    Camara::Client.new(throttle: instance_double(Camara::Throttle, reserve: [ 0, true ]),
                       breaker: instance_double(Camara::CircuitBreaker),
                       photo_breaker: instance_double(Camara::CircuitBreaker, allow!: nil, success: nil, failure: nil))
  end
  let(:deputy) { create(:deputy) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  def answer(**response) = stub_request(:head, deputy.photo_url).to_return(**response)

  it "marks a photo that is there" do
    answer(status: 200, headers: { "Content-Type" => "image/jpeg" })

    described_class.perform_now(deputy.external_id)

    expect(deputy.reload.photo_available).to be(true)
  end

  it "marks a photo that is not" do
    answer(status: 404)

    described_class.perform_now(deputy.external_id)

    expect(deputy.reload.photo_available).to be(false)
  end

  it "leaves it unknown, and tries again, when the server fails" do
    answer(status: 503)

    expect { described_class.perform_now(deputy.external_id) }.to have_enqueued_job(described_class)
    expect(deputy.reload.photo_available).to be_nil
  end

  it "never asks another host" do
    deputy.update!(photo_url: "https://example.com/a.jpg")

    described_class.perform_now(deputy.external_id)

    expect(a_request(:any, /example/)).not_to have_been_made
  end
end
