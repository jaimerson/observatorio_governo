# Presentation logic for the deputy page, kept out of the view and the model.
# Wraps a Deputy (everything else is delegated to it) together with the view
# context, for translations, date formatting and safe links.
class DeputyDecorator < SimpleDelegator
  SOURCE_LABEL = "dadosabertos.camara.leg.br".freeze
  SOURCE_URL = "https://#{SOURCE_LABEL}/api/v2/deputados".freeze

  def initialize(deputy, view)
    super(deputy)
    @view = view
  end

  def deputy = __getobj__

  # "17 de maio de 1980 · Recife/PE", just the date when the place is unknown, or nil.
  def birth
    return if birth_date.blank?

    date = @view.l(birth_date, format: :long)
    return date if birth_city.blank?

    @view.t("deputies.show.about.birth_value", date: date,
                                               place: [ birth_city, birth_state&.abbreviation ].compact_blank.join("/"))
  end

  # The AI summary in the page's language, unless somebody hid it.
  def summary_text
    ai_summary&.[](I18n.locale.to_s).presence unless ai_summary_hidden?
  end

  def deceased
    @view.l(died_on, format: :long) if died_on
  end

  def sex_label
    @view.t("deputies.sex.#{sex}") if sex.present?
  end

  def party_label
    "#{party.identifier} · #{party.name}" if party
  end

  # Office as "Prédio 4, 6º andar, sala 639" (only when we know the room).
  def office
    return if office_room.blank?

    @view.t("deputies.show.contact.office_value", building: office_building, floor: office_floor, room: office_room)
  end

  # The office address if there is one, else the deputy's own.
  def contact_email = office_email.presence || email

  def email_link
    @view.mail_to(contact_email, nil, class: "text-emerald-700 hover:underline") if contact_email.present?
  end

  def phone_link = @view.phone_link(office_phone)

  def website_link
    @view.external_link(website_url, class: "break-all text-emerald-700 hover:underline")
  end

  # One block link per social profile, without the scheme and "www.".
  def social_links
    return if social_urls.blank?

    @view.safe_join(social_urls.filter_map do |url|
      @view.external_link(url, url.sub(%r{\Ahttps?://(www\.)?}i, ""),
                          class: "block break-all text-emerald-700 hover:underline")
    end)
  end

  def contact?
    [ contact_email, office, office_phone, website_url ].any?(&:present?) || social_urls.present?
  end

  # Where this deputy's data comes from. Built from the numeric id and a fixed host,
  # never from a stored URL.
  def external_api_url
    "#{SOURCE_URL}/#{Integer(external_id)}"
  end

  def details_fetched? = details_fetched_at.present?
end
