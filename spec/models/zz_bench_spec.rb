require "rails_helper"
RSpec.describe DeputySearch, :search do
  it "bench 8000" do
    first = %w[Maria João José Ana Carlos Luiz Antônio Francisco Paulo Pedro Lucas Marcos Raimundo Sebastião Manoel Joaquim
               Marina Mário Marta Márcio]
    last = %w[Silva Souza Santos Oliveira Lima Costa Pereira Ferreira Alves Rodrigues Gomes Martins Araújo Barbosa Ribeiro
              Carvalho Rocha Dias Moreira Nunes]
    now = Time.current
    random = Random.new(1)
    rows = 8000.times.map do |i|
      { external_id: 500_000 + i, created_at: now, updated_at: now,
        name: "#{first.sample(random: random)} #{last.sample(random: random)} #{last.sample(random: random)}",
        situation: (i < 500 ? "Exercício" : "Fim de Mandato") }
    end
    Deputy.insert_all!(rows)
    { "Nikolas Ferreira" => "Exercício", "Natália Bonavides" => "Exercício" }.each { |n, s| create(:deputy, name: n, situation: s) }
    create(:deputy, name: "Marjorie Silveira", situation: "Fim de Mandato")
    Deputy.reindex
    refresh_search_index
    now_s = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    time = ->(&b) { t = now_s.(); 3.times { b.() }; ((now_s.() - t) / 3 * 1000).round }
    run = lambda do |label|
      [ "a", "ma", "maria", "maria silva", "Nicolas", "Nata", "Marja", "Bonavudes", "Jose Sousa", "Olivera" ].each do |q|
        res = described_class.new(query: q).results
        sug = described_class.suggest(q)
        office = res.deputies.count(&:in_office?)
        t1 = time.() { described_class.new(query: q).results }
        t2 = time.() { described_class.suggest(q) }
        puts "#{label} #{q.ljust(12)} total=#{res.total} inoffice_on_p1=#{office}/#{res.deputies.size} page #{t1}ms suggest #{t2}ms | " \
             "#{sug.first(3).map { |d| d.name + (d.in_office? ? '*' : '') }.join(', ')}"
      end
    end
    run.("es ")
    allow(Deputy).to receive(:search).and_raise(Faraday::ConnectionFailed.new("down"))
    allow(IssueReporter).to receive(:warn)
    run.("sql")
  end
end
