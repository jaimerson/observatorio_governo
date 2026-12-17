namespace :fetch do
  desc "Fetch all parties from the Câmara API into the parties table (synchronous)"
  task parties: :environment do
    client = Camara::Client.new
    page = 1
    loop do
      body = Camara::Patiently.call { client.parties(page: page) }
      count = Party.import_page(body)
      puts "page #{page}: #{count} parties"
      break unless Camara::Client.next_page?(body)

      page += 1
    end
    puts "Done: #{Party.count} parties stored."
  end
end
