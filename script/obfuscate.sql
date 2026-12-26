-- Scrubs personal and sensitive data from a copy of the production database before it becomes the
-- development dump (DatabaseBackup::Development, see docs/backups.md).
--
-- It runs with psql against a throwaway database inside the Job's pod (never production), in one
-- transaction: the first error rolls everything back and no dump is published.
--
-- When a table gets users or other sensitive data, overwrite it here,
-- e.g.   UPDATE users SET email = 'user-' || id || '@example.com', name = 'User ' || id;
-- Candidates already in the schema: deputies.cpf and expenses.supplier_tax_id (see CLAUDE.md, rule 7).

-- News descriptions are journalists' text that can name private people; development doesn't need them.
UPDATE news_articles SET description = NULL;

-- TSE candidates who are not one of our deputies are private people (CPF, name, what they own): only the
-- deputies' own candidacies, and their assets, stay. Deleting is all it takes: nothing else points at them.
DELETE FROM declared_assets WHERE candidacy_id IN (SELECT id FROM candidacies WHERE deputy_id IS NULL);
DELETE FROM candidacies WHERE deputy_id IS NULL;
-- What is kept is the deputies' own candidacies, whose CPF is what ties them to deputies (deputies.cpf stays too).

-- Accounts are people: drop every real one and add the sample users. Tables that hang off users (what they
-- follow, #37) must be emptied here too, before this.
DELETE FROM follows;
DELETE FROM users;
\ir sample_users.sql
