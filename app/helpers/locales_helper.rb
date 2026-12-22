module LocalesHelper
  # The flag shown for each locale we ship: app/assets/images/flags/<name>.svg
  # (SVG files rather than emoji, which Windows doesn't render).
  LOCALE_FLAGS = { "pt-BR" => "br", "en" => "us" }.freeze

  def locale_options
    I18n.available_locales.map(&:to_s).filter_map do |code|
      next unless LOCALE_FLAGS.key?(code)

      { code: code, flag: LOCALE_FLAGS[code], name: t("app.locale.names.#{code}"), current: code == I18n.locale.to_s }
    end
  end

  # Decorative: the link or summary carries the accessible name.
  def locale_flag(option)
    image_tag("flags/#{option[:flag]}.svg", alt: "", class: "h-4 w-6 rounded-sm shadow-sm ring-1 ring-slate-300",
                                            aria: { hidden: true })
  end

  # The current page in another language (explicit, so it also overrides a stored preference).
  def locale_path(code)
    "#{request.path}?#{request.query_parameters.merge("locale" => code).to_query}"
  end
end
