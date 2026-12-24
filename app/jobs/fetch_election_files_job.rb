# Weekly: looks at the TSE portal for election files we have not imported (a new election's, or an updated general
# election's) and starts ImportElectionFileJob, which works through them one at a time. The first run imports
# every election back to 2006, which takes a while (the municipal years are big files). Downloads, not the Câmara
# API, so no throttle: see Tse::Client.
class FetchElectionFilesJob < ApplicationJob
  queue_as :default

  retry_on Tse::Error, wait: :polynomially_longer, attempts: 6

  def perform
    ImportElectionFileJob.perform_later if ElectionFilePlan.refresh.positive?
  end
end
