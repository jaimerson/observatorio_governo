require "rails_helper"

RSpec.describe "Locale files" do
  def keys(locale)
    flatten = ->(hash, prefix = nil) do
      hash.flat_map { |k, v| v.is_a?(Hash) ? flatten.(v, [ prefix, k ].compact.join(".")) : [ [ prefix, k ].compact.join(".") ] }
    end
    flatten.(YAML.load_file(Rails.root.join("config/locales/#{locale}.yml")).fetch(locale.to_s))
  end

  it "defines the same keys in pt-BR and en" do
    expect(keys("pt-BR")).to match_array(keys("en"))
  end

  it "makes pt-BR the default" do
    expect(I18n.default_locale).to eq(:"pt-BR")
  end
end
