# Runs after the rollout (`rails data:migrate`), with the new code live in web and Sidekiq,
# so it may queue jobs. Do not reindex: the search index is rebuilt at the end of every deploy.
# Must be idempotent.
# The API says "Exercício" for some deputies of legislatures long over, and we stored it as received.
class EndStaleInOfficeDeputies < DataMigration
  def up
    over = Legislature.where(ends_on: ...Date.current).select(:id)
    Deputy.in_office.where(legislature_id: over).find_each do |deputy|
      deputy.update!(situation: Deputy::TERM_ENDED)
      deputy.close_open_office_periods
    end
  end
end
