# For the jobs that make up StatsChain. They take `chain_deputy:` (the deputy's external id)
# when run as a step of the chain, and then queue the next step; run on their own
# (backfill, console) they leave it out and nothing follows. A step that fails for good
# doesn't stall the chain: it moves on to the next deputy.
module StatsChained
  extend ActiveSupport::Concern

  included do
    after_discard do |job, _error|
      deputy = job.chained_deputy
      StatsChain.skip(deputy) if deputy
    end
  end

  def chained_deputy
    id = arguments.last[:chain_deputy] if arguments.last.is_a?(Hash)
    Deputy.find_by(external_id: id) if id
  end

  private

  def continue_chain(chain_deputy)
    StatsChain.advance(Deputy.find_by!(external_id: chain_deputy)) if chain_deputy
  end
end
