# HEAD of a deputy's photo, to keep `deputies.photo_available`: the website has none for many of them.
# Follows every fetch of their details.
class CheckDeputyPhotoJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def self.enqueue_for(deputy)
    perform_later(deputy.external_id) if Camara::Client.photo_url?(deputy.photo_url)
  end

  def perform(external_id)
    deputy = Deputy.find_by(external_id: external_id)
    return unless deputy && Camara::Client.photo_url?(deputy.photo_url)

    deputy.record_photo_availability(camara.photo?(deputy.photo_url))
  end
end
