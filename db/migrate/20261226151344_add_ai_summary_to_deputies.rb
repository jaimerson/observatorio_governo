class AddAiSummaryToDeputies < ActiveRecord::Migration[8.1]
  def change
    add_column :deputies, :ai_summary, :jsonb
    add_column :deputies, :ai_summary_generated_at, :datetime
    add_column :deputies, :ai_summary_input_digest, :string
    add_column :deputies, :ai_summary_input_tokens, :integer
    add_column :deputies, :ai_summary_output_tokens, :integer
    add_column :deputies, :ai_summary_hidden, :boolean, null: false, default: false
  end
end
