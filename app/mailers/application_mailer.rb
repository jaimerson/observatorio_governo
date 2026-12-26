class ApplicationMailer < ActionMailer::Base
  default from: -> { AuthSettings.mail_from }
  layout "mailer"
end
