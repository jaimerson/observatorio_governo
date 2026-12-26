# Something a user follows (see the migration). Only ever read for the user it belongs to.
class Follow < ApplicationRecord
  # The names forms use for what can be followed.
  TARGETS = { "deputado" => Deputy, "partido" => Party, "estado" => State }.freeze

  belongs_to :user
  belongs_to :deputy, optional: true
  belongs_to :party, optional: true
  belongs_to :state, optional: true

  self.filter_attributes += %i[deputy_id party_id state_id]

  # Following twice is fine.
  def self.add(user, target) = insert_all([ { user_id: user.id, **key(target) } ])
  def self.remove(user, target) = where(user_id: user.id, **key(target)).delete_all
  def self.key(target) = { "#{target.class.model_name.singular}_id": target.id }

  def target = deputy || party || state
end
