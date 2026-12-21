# For the jobs that make up StatsChain. They take `chain_deputy:` (the deputy's external id) and
# `chain_window:` ("current" or "history") when run as a step of a chain, and then queue the next
# step; run on their own (console) they leave them out and nothing follows. A step that fails
# for good doesn't stall the chain: it moves on.
module StatsChained
  extend ActiveSupport::Concern

  included do
    after_discard do |job, error|
      job.give_up(error)
    end
  end

  def chained_deputy
    id = chain_options[:chain_deputy]
    Deputy.find_by(external_id: id) if id
  end

  def chained_window = (chain_options[:chain_window] || "current").to_sym

  # What to do when the step has failed for good. By default the deputy is skipped (the chain moves
  # on); a job whose failure is specific to a small piece of the work overrides this.
  def give_up(_error)
    deputy = chained_deputy
    StatsChain.skip(deputy, window: chained_window) if deputy
  end

  private

  def chain_options = arguments.last.is_a?(Hash) ? arguments.last : {}

  def continue_chain(chain_deputy, chain_window)
    return unless chain_deputy

    StatsChain.advance(Deputy.find_by!(external_id: chain_deputy), window: (chain_window || "current").to_sym)
  end
end
