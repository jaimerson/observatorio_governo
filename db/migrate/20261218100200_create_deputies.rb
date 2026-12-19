class CreateDeputies < ActiveRecord::Migration[8.1]
  def change
    create_table :deputies do |t|
      t.integer :external_id, null: false              # "id" in /deputados
      t.string :kind, null: false, default: "federal"   # federal | state

      # From the list endpoint (/deputados)
      t.string :name, null: false                       # "nome"
      t.string :email
      t.string :photo_url                               # "urlFoto"
      t.string :uri
      t.references :party, foreign_key: { on_delete: :nullify }
      t.references :state, foreign_key: { on_delete: :nullify }
      t.references :legislature, foreign_key: { on_delete: :nullify }

      # From the detail endpoint (/deputados/{id}); never the CPF, we don't need it
      t.string :electoral_name                          # "ultimoStatus.nomeEleitoral"
      t.string :civil_name                              # "nomeCivil"
      t.string :situation                               # "ultimoStatus.situacao"
      t.string :electoral_condition                     # "ultimoStatus.condicaoEleitoral"
      t.string :sex, limit: 1                           # "sexo": M | F
      t.date :birth_date
      t.date :died_on
      t.string :birth_city                              # "municipioNascimento"
      t.references :birth_state, foreign_key: { to_table: :states, on_delete: :nullify }
      t.string :education                               # "escolaridade"
      t.string :website_url
      t.jsonb :social_urls, null: false, default: []    # "redeSocial"
      t.string :office_building                         # "gabinete.predio"
      t.string :office_room                             # "gabinete.sala"
      t.string :office_floor                            # "gabinete.andar"
      t.string :office_phone                            # "gabinete.telefone"
      t.string :office_email                            # "gabinete.email"
      t.datetime :details_fetched_at

      t.timestamps
    end
    add_index :deputies, :external_id, unique: true
    add_index :deputies, :kind
    add_index :deputies, :name
  end
end
