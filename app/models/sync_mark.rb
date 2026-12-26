# How far a job that walks the API by date has got: the last day it fully covered.
class SyncMark < ApplicationRecord
  def self.reached(name) = where(name: name).pick(:reached_on)

  def self.reach!(name, date)
    upsert({ name: name, reached_on: date }, unique_by: :name)
  end
end
