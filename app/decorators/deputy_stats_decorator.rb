# Turns DeputyPageQuery::Stats into the cards on the deputy page: a headline value, a caption and notes
# (figures still being collected are flagged as partial, never presented as complete). A card
# with no value yet is shown as an "Em breve" placeholder.
class DeputyStatsDecorator
  Card = Data.define(:key, :value, :caption, :notes, :partial, :path) do
    def pending? = value.nil?
  end

  CURRENCY_UNIT = "R$".freeze

  def initialize(stats, view)
    @stats = stats
    @view = view
  end

  def cards = [ years, spending, proposed, approved ]

  # What an empty card says: :soon while we are still collecting; for a former deputy we are done with, :no_data
  # when there is nothing to show and :incomplete when we may have missed it.
  def placeholder_state(key)
    return :soon unless stats.deputy.former? && stats.deputy.backfill_completed_at

    stats.no_data.include?(key) ? :no_data : :incomplete
  end

  private

  attr_reader :stats, :view

  def t(key, **options) = view.t("deputies.show.stats.#{key}", **options)

  def legislature_number = stats.legislature&.external_id

  def years
    service = stats.service
    return Card.new(:years, nil, nil, [], false, nil) unless service

    value = duration(service.days)
    value = t("years.at_least", duration: value) unless service.days_complete
    caption = t("years.caption", count: service.terms, since: service.since.year)
    Card.new(:years, value, caption, [], false, nil)
  end

  def spending
    spending = stats.spending
    return former_spending(spending) if spending && spending.months_expected.zero? && spending.all_done.positive?
    return Card.new(:spending, nil, nil, [], false, nil) unless spending && spending.months_done.positive?

    notes = []
    unless spending.complete?
      notes << t("partial_months", done: spending.months_done, expected: spending.months_expected)
    end
    if spending.total_complete? && spending.all_expected > spending.months_expected
      notes << t("spending.total", amount: money(spending.total_cents))
    end
    Card.new(:spending, money(spending.legislature_cents), t("spending.caption", number: legislature_number), notes,
             !spending.complete?, view.deputy_expenses_path(stats.deputy))
  end

  # Someone who did not sit in this legislature: what was spent since the data starts.
  def former_spending(spending)
    notes = []
    unless spending.total_complete?
      notes << t("partial_months", done: spending.all_done, expected: spending.all_expected)
    end
    Card.new(:spending, money(spending.total_cents), t("spending.since", year: ExpensePlan::EARLIEST_YEAR), notes,
             !spending.total_complete?, view.deputy_expenses_path(stats.deputy))
  end

  def proposed
    bills = stats.bills
    return Card.new(:proposed, nil, nil, [], false, nil) unless bills

    notes = []
    notes << t("proposed.total", count: bills.proposed_total) if bills.proposed_total > bills.proposed
    Card.new(:proposed, view.number_with_delimiter(bills.proposed), t("proposed.caption", number: legislature_number),
             notes, false, view.deputy_projects_path(stats.deputy))
  end

  def approved
    bills = stats.bills
    return Card.new(:approved, nil, nil, [], false, nil) unless bills

    notes = []
    notes << t("approved.split", law: bills.became_law, senate: bills.awaiting_senate) if bills.approved.positive?
    notes << t("approved.unchecked", count: bills.unchecked) unless bills.approved_complete?
    notes << t("approved.total",
               count: bills.approved_total) if bills.approved_total_complete? && bills.approved_total > bills.approved
    Card.new(:approved, view.number_with_delimiter(bills.approved), t("approved.caption", number: legislature_number),
             notes, !bills.approved_complete?, view.deputy_projects_path(stats.deputy, filtro: "aprovados"))
  end

  # "8 anos e 3 meses", "5 meses", "2 anos".
  def duration(days)
    parts = ActiveSupport::Duration.build(days.days.to_i).parts
    years = parts.fetch(:years, 0)
    months = parts.fetch(:months, 0)
    texts = []
    texts << t("duration.years", count: years) if years.positive?
    texts << t("duration.months", count: months) if months.positive? || texts.empty?
    texts.join(t("duration.and"))
  end

  def money(cents)
    view.number_to_currency(cents / 100.0, unit: CURRENCY_UNIT, precision: 0)
  end
end
