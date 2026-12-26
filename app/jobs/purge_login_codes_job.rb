# Pending sign-ups are not accounts: once their code has expired, the name and address go.
class PurgeLoginCodesJob < ApplicationJob
  queue_as :default

  def perform
    LoginCode.expired.delete_all
  end
end
