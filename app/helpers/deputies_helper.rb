module DeputiesHelper
  # A link to a third-party site. Re-validates the scheme at render time (defense in
  # depth on top of HttpUrl.sanitize) and opens safely; returns nil for anything else.
  def external_link(url, label = nil, **options)
    safe = HttpUrl.sanitize(url)
    return if safe.nil?

    link_to(label || safe, safe, **options, rel: "noopener nofollow", target: "_blank")
  end

  # The Câmara API gives deputies' office phones as a bare local number
  # ("3215-5639"). The offices are in Brasília, so we assume area code 61 (our
  # assumption, not something the API states).
  OFFICE_AREA_CODE = "61"
  LOCAL_PHONE = /\A(\d{4})-?(\d{4})\z/

  # "(61) 3215-5639" as a tel: link. Anything that doesn't look like a local number
  # is shown as plain text, unlinked.
  def phone_link(number)
    match = LOCAL_PHONE.match(number.to_s.strip)
    return number.presence unless match

    link_to("(#{OFFICE_AREA_CODE}) #{match[1]}-#{match[2]}", "tel:+55#{OFFICE_AREA_CODE}#{match[1]}#{match[2]}",
            class: "text-emerald-700 hover:underline")
  end
end
