-- The three made-up users of development databases, defined here only: `rails db:seed` runs this file and
-- script/obfuscate.sql includes it, so they cannot drift apart. No sessions: one is made at each sign-in.
INSERT INTO users (name, email, created_at, updated_at) VALUES
  ('Ana Exemplo', 'ana@example.com', now(), now()),
  ('Bruno Exemplo', 'bruno@example.com', now(), now()),
  ('Carla Exemplo', 'carla@example.com', now(), now())
ON CONFLICT (email) DO NOTHING;
