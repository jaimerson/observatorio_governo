module LocalesHelper
  # Inline SVG flags (emoji flags don't render on every platform, Windows for one).
  # Static markup, so safe to mark html_safe. Simplified: recognisable at 24px.
  FLAGS = {
    "pt-BR" => <<~SVG,
      <svg viewBox="0 0 28 20" class="h-4 w-6 rounded-sm shadow-sm ring-1 ring-slate-300" aria-hidden="true" focusable="false">
        <rect width="28" height="20" fill="#009c3b"/>
        <path d="M14 2 26 10 14 18 2 10Z" fill="#ffdf00"/>
        <circle cx="14" cy="10" r="4.6" fill="#002776"/>
        <path d="M9.6 9.2C12.4 8.3 16 8.9 18.4 11" stroke="#fff" stroke-width="1" fill="none"/>
      </svg>
    SVG
    "en" => <<~SVG
      <svg viewBox="0 0 28 20" class="h-4 w-6 rounded-sm shadow-sm ring-1 ring-slate-300" aria-hidden="true" focusable="false">
        <rect width="28" height="20" fill="#fff"/>
        <g fill="#b22234">
          <rect y="0" width="28" height="1.54"/><rect y="3.08" width="28" height="1.54"/><rect y="6.15" width="28" height="1.54"/>
          <rect y="9.23" width="28" height="1.54"/><rect y="12.3" width="28" height="1.54"/><rect y="15.4" width="28" height="1.54"/>
          <rect y="18.46" width="28" height="1.54"/>
        </g>
        <rect width="11.2" height="10.77" fill="#3c3b6e"/>
        <g fill="#fff">
          <circle cx="2" cy="2" r=".6"/><circle cx="5.6" cy="2" r=".6"/><circle cx="9.2" cy="2" r=".6"/>
          <circle cx="3.8" cy="5.4" r=".6"/><circle cx="7.4" cy="5.4" r=".6"/>
          <circle cx="2" cy="8.8" r=".6"/><circle cx="5.6" cy="8.8" r=".6"/><circle cx="9.2" cy="8.8" r=".6"/>
        </g>
      </svg>
    SVG
  }.freeze

  def locale_options
    I18n.available_locales.map(&:to_s).filter_map do |code|
      next unless FLAGS.key?(code)

      { code: code, flag: FLAGS[code].html_safe, name: t("app.locale.names.#{code}"), current: code == I18n.locale.to_s }
    end
  end

  # The current page in another language (explicit, so it also overrides a stored preference).
  def locale_path(code)
    "#{request.path}?#{request.query_parameters.merge("locale" => code).to_query}"
  end
end
