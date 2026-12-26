# "This story was linked by mistake": two ids, nothing stored, nothing about the visitor (see ReportNewsLinkJob).
class NewsReportsController < ApplicationController
  # No session in this app, so no token; all a forged post can do is send one more (rate limited) warning.
  skip_forgery_protection
  rate_limit to: 5, within: 1.minute, name: "news_reports", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def create
    deputy = Deputy.find_by(id: params[:deputy].to_s) if params[:deputy].present?
    subject = deputy || (Party.find_by(id: params[:party].to_s) if params[:party].present?)
    article = subject && NewsMentionsQuery.call(subject).find_by(id: params[:news_article_id].to_s)
    return head :not_found unless article

    ReportNewsLinkJob.perform_later(article.id, subject.class.name, subject.id)
    return redirect_to deputy_news_index_path(deputy, avisado: 1), status: :see_other if deputy

    redirect_back_or_to root_path, allow_other_host: false, status: :see_other
  end
end
