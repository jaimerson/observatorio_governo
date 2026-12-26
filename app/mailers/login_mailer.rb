# The only mails the site sends.
class LoginMailer < ApplicationMailer
  def code(email, code)
    @code = code
    mail(to: email, subject: t("login_mailer.code.subject"))
  end

  def no_account(email)
    @url = login_url
    mail(to: email, subject: t("login_mailer.no_account.subject"))
  end
end
