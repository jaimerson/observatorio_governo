require "rails_helper"

# The rules of NewsClassification, case by case. Every person here is invented.
RSpec.describe NewsClassification do
  let(:sp) { build_state("SP", "São Paulo") }
  let(:ce) { build_state("CE", "Ceará") }
  let(:pt) { party(1, "PT", "Partido dos Trabalhadores") }
  let(:pl) { party(2, "PL", "Partido Liberal") }
  let(:novo) { party(3, "NOVO", "Partido Novo") }
  let(:maria) { deputy(10, "Maria Quitéria Sampaio", pt, sp) }
  let(:tobias) { deputy(11, "Tobias", pl, ce) }
  let(:parties) { [ pt, pl, novo ] }
  let(:aliases) { { "parties" => { "PL" => { "ambiguous" => true }, "NOVO" => { "forms" => [ "Novo" ], "ambiguous" => true } } } }
  let(:classification) do
    described_class.new(NewsMatching::Roster.new(deputies: [ maria, tobias ], parties: parties, aliases: aliases))
  end

  def build_state(abbreviation, name) = State.new(abbreviation: abbreviation, name: name)
  def party(id, identifier, name) = Party.new(id: id, identifier: identifier, name: name)

  def deputy(id, name, party, state)
    Deputy.new(id: id, external_id: id, name: name, party_id: party.id, state: state)
  end

  def deputies(title, description = nil) = classification.call(title: title, description: description).deputies.map(&:id)

  def about(title, description = nil)
    classification.call(title: title, description: description).parties.map(&:id)
  end

  it "links a name with a title or a party-state mark, ignoring accents" do
    expect(deputies("Deputada Maria Quiteria Sampaio apresenta projeto")).to eq([ 10 ])
    expect(deputies("Maria Quitéria Sampaio (PT-SP) apresenta projeto")).to eq([ 10 ])
    expect(deputies("Comissão ouve relatora", "A proposta é de Maria Quitéria Sampaio, dizem deputados.")).to eq([ 10 ])
  end

  it "does not link a name with nothing around it, or written as ordinary words" do
    expect(deputies("Maria Quitéria Sampaio vence corrida de rua")).to eq([])
    expect(deputies("A maria quitéria sampaio da receita, diz deputado")).to eq([])
    expect(deputies("Maria, Quitéria e Sampaio se reúnem na Câmara")).to eq([])
  end

  it "rejects homonyms: another state, another office, a former deputy, a relative" do
    expect(deputies("Maria Quitéria Sampaio (PSB-CE) é presa")).to eq([])
    expect(deputies("Senadora Maria Quitéria Sampaio discursa na Câmara")).to eq([])
    expect(deputies("Vereadora Maria Quitéria Sampaio critica deputados")).to eq([])
    expect(deputies("Ex-deputada Maria Quitéria Sampaio é condenada")).to eq([])
    expect(deputies("Deputado estadual Tobias Filho é investigado")).to eq([])
    expect(deputies("Deputada Maria Quitéria Sampaio Neto fala")).to eq([])
  end

  it "needs a title or the party-state mark for a single-word name" do
    expect(deputies("Tobias marca dois gols", "O atacante falou sobre a Câmara.")).to eq([])
    expect(deputies("Deputado Tobias propõe lei")).to eq([ 11 ])
    expect(deputies("Projeto de Tobias (PL-CE) avança")).to eq([ 11 ])
    expect(deputies("Deputado João Tobias propõe lei")).to eq([])
  end

  it "keeps the sentence after an abbreviation together" do
    expect(deputies("Projeto avança", "O texto é do dep. Tobias e vai a plenário.")).to eq([ 11 ])
  end

  it "links neither of two namesakes without their party or state" do
    twin = deputy(12, "Maria Quitéria Sampaio", pl, ce)
    both = described_class.new(NewsMatching::Roster.new(deputies: [ maria, twin ], parties: parties, aliases: {}))

    expect(both.call(title: "Deputada Maria Quitéria Sampaio fala", description: nil).deputies).to eq([])
    expect(both.call(title: "Maria Quitéria Sampaio (PL-CE) fala", description: nil).deputies.map(&:id)).to eq([ 12 ])
  end

  it "uses the aliases of config/news_aliases.yml" do
    roster = NewsMatching::Roster.new(deputies: [ tobias ], parties: parties,
                                      aliases: { "deputies" => { 11 => [ "Tobias da Feira" ] } })

    result = described_class.new(roster).call(title: "Deputado Tobias da Feira propõe lei", description: nil)

    expect(result.deputies.map(&:id)).to eq([ 11 ])
  end

  it "links a party that is the subject" do
    expect(about("PT anuncia apoio ao governo")).to eq([ 1 ])
    expect(about("Comissão se divide", "A bancada do PT votou contra.")).to eq([ 1 ])
    expect(about("Partido Liberal escolhe presidente")).to eq([ 2 ])
    expect(about("Bancada do PL fecha questão")).to eq([ 2 ])
    expect(about("Partido Novo vai ao Supremo")).to eq([ 3 ])
  end

  it "does not link an incidental party, a bill or an ordinary word" do
    expect(about("Deputado do PT é investigado")).to eq([])
    expect(about("Relator, Fulano (PT-SP), lê parecer", "O deputado Beltrano, do PT, discordou.")).to eq([])
    expect(about("Líder do PL critica decisão")).to eq([])
    expect(about("Comissão ouve convidados", "Para o líder da bancada do PT, o texto é bom.")).to eq([])
    expect(about("PL 1234 é aprovado", "O PL das apostas segue ao Senado.")).to eq([])
    expect(about("Novo ministro toma posse", "Um novo nome. Novo cargo.")).to eq([])
    expect(about("Comissão aprova texto", "O pt não comentou.")).to eq([])
  end

  it "throws nothing away while there is nobody to match" do
    expect(described_class.new(NewsMatching::Roster.new(deputies: [], parties: parties))).not_to be_ready
  end

  it "loads the deputies of the current legislature and the parties from the database" do
    current = create(:legislature, external_id: 57, starts_on: Date.current - 1.year, ends_on: Date.current + 1.year)
    old = create(:legislature, external_id: 56, starts_on: Date.current - 5.years, ends_on: Date.current - 1.year - 1)
    here = create(:deputy, legislature: current)
    create(:deputy, legislature: old)

    expect(NewsMatching::Roster.load.people.map(&:id)).to eq([ here.id ])
  end
end
