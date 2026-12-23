require "csv"
require "tempfile"
require "zip"

module Tse
  # Reads the country-wide CSV (`*_BRASIL.csv`) out of one of the TSE's ZIPs, row by row. The files are ISO-8859-1,
  # `;`-separated, and up to a few hundred MB for the municipal elections, so the CSV is unpacked to a temporary file
  # and streamed from there; nothing big is held in memory.
  module Archive
    def self.each_row(zip_path, &block)
      Zip::File.open(zip_path) do |zip|
        entry = zip.entries.find { |e| e.name.match?(/_BRASIL\.csv\z/i) }
        raise Error, "no *_BRASIL.csv in #{File.basename(zip_path)}" unless entry

        Tempfile.create([ "tse", ".csv" ], binmode: true) do |file|
          entry.get_input_stream { |input| IO.copy_stream(input, file) }
          file.flush
          CSV.foreach(file.path, col_sep: ";", encoding: "ISO-8859-1:UTF-8", headers: true, liberal_parsing: true,
                                 &block)
        end
      end
    rescue Zip::Error => e
      raise Error, "unreadable ZIP: #{e.class}"
    end
  end
end
