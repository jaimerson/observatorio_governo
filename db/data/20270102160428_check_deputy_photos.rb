# Runs after the rollout (`rails data:migrate`), with the new code live in web and Sidekiq,
# so it may queue jobs. Do not reindex: the search index is rebuilt at the end of every deploy.
# Must be idempotent.
# Checks the photos of everyone already stored: most are never fetched again.
class CheckDeputyPhotos < DataMigration
  def up
    step = Camara::Client.default_throttle.interval * 2 # leaves half the request budget to everything else
    Deputy.where(photo_available: nil).with_photo.order(Deputy.in_office_first, :id).each_with_index do |deputy, i|
      CheckDeputyPhotoJob.set(wait: (i * step).seconds).perform_later(deputy.external_id)
    end
  end
end
