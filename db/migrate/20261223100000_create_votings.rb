class CreateVotings < ActiveRecord::Migration[8.1]
  def change
    # A voting (votação) held in the Câmara; one row per API id ("2579088-31"), however often it is listed.
    create_table :votings do |t|
      t.string :external_id, null: false
      t.date :voted_on, null: false
      t.datetime :registered_at, null: false
      t.string :body_code # siglaOrgao: PLEN, a committee...
      t.text :description
      t.boolean :approved # aprovacao; null when the vote was not decided by a count (or is unknown)
      t.datetime :votes_fetched_at
      t.datetime :votes_failed_at
      t.integer :votes_total # how many votes the API lists (ours may be fewer: only the deputies we have)
      t.datetime :detail_fetched_at
      t.datetime :detail_failed_at
      t.timestamps
      t.index :external_id, unique: true
      t.index %i[voted_on id]
      t.index :votes_fetched_at, where: "votes_fetched_at IS NULL", name: "index_votings_pending_votes"
    end

    # Which bills a voting was about. The bills themselves live only in `propositions` (unique by
    # external_id), never copied here.
    create_table :voting_propositions do |t|
      t.references :voting, null: false, foreign_key: true
      t.references :proposition, null: false, foreign_key: true
      t.index %i[voting_id proposition_id], unique: true
    end

    # How one deputy voted in one voting (only nominal votings have these).
    create_table :votes do |t|
      t.references :voting, null: false, foreign_key: true, index: false # the two indexes below cover both
      t.references :deputy, null: false, foreign_key: true, index: false
      t.string :choice, null: false # tipoVoto: Sim, Não, Abstenção, Obstrução, Art. 17...
      t.string :party_code # the party's acronym when he voted (it changes over a career)
      t.datetime :registered_at
      t.index %i[voting_id deputy_id], unique: true
      t.index %i[deputy_id voting_id]
    end

    # Which month's votings have been listed and fetched (the API lists at most three months at a time).
    create_table :voting_months do |t|
      t.integer :year, limit: 2, null: false
      t.integer :month, limit: 2, null: false
      t.datetime :requested_at
      t.datetime :listed_at
      t.datetime :completed_at
      t.datetime :failed_at
      t.timestamps
      t.index %i[year month], unique: true
    end
  end
end
