# One index per environment, so tests never touch development data.
# The server URL comes from ELASTICSEARCH_URL (default http://localhost:9200).
Searchkick.index_prefix = "observatorio_#{Rails.env}"
