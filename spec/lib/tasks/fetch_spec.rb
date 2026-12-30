require "rails_helper"
require "rake"

RSpec.describe "fetch:parties" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("fetch:parties") }

  let(:client) { instance_double(Camara::Client) }
  let(:task) { Rake::Task["fetch:parties"] }

  before do
    allow(Camara::Client).to receive(:new).and_return(client)
    allow(Camara::Patiently).to receive(:sleep)
    task.reenable
  end

  def item(id, sigla) = { "id" => id, "sigla" => sigla, "nome" => "Partido #{sigla}", "uri" => "u" }

  it "stores every page synchronously, waiting out the throttle, without enqueueing jobs" do
    next_link = [ { "rel" => "next", "href" => "x" } ]
    throttled_once = true
    allow(client).to receive(:parties) do |page:, since: nil|
      next { "dados" => [ item(3, "PFL") ], "links" => [] } if since

      if page == 1 && throttled_once
        throttled_once = false
        raise Camara::Throttled.new(0.1)
      end
      page == 1 ? { "dados" => [ item(1, "AAA") ], "links" => next_link } : { "dados" => [ item(2, "BBB") ], "links" => [ { "rel" => "previous", "href" => "x" } ] }
    end

    expect { expect { task.invoke }.to output(/parties: 2/).to_stdout }.not_to have_enqueued_job

    expect(Party.pluck(:identifier, :seated)).to contain_exactly([ "AAA", true ], [ "BBB", true ], [ "PFL", false ])
  end
end
