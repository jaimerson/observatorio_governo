class AddPhotoAvailableToDeputies < ActiveRecord::Migration[8.1]
  def change
    add_column :deputies, :photo_available, :boolean
  end
end
