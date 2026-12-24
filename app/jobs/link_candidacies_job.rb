# Ties candidacies to the deputies whose CPF they carry (see Candidacy.link_deputies). Runs after the daily deputy
# details, which is when a new deputy's CPF arrives. Database only.
class LinkCandidaciesJob < ApplicationJob
  queue_as :default

  def perform = Candidacy.link_deputies
end
