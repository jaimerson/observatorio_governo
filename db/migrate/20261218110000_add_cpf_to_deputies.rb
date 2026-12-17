class AddCpfToDeputies < ActiveRecord::Migration[8.1]
  def change
    # The CPF the Câmara API publishes for each deputy, as 11 digits. Sensitive: kept
    # for future use (e.g. matching other datasets), never shown, indexed or logged.
    add_column :deputies, :cpf, :string, limit: 11
    add_index :deputies, :cpf
  end
end
