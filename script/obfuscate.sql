-- Scrubs personal and sensitive data from a copy of the production database before it becomes the
-- development dump (DatabaseBackup::Development, see docs/backups.md).
--
-- It runs with psql against a throwaway database inside the Job's pod (never production), in one
-- transaction: the first error rolls everything back and no dump is published.
--
-- Nothing to scrub yet. When a table gets users or other sensitive columns, overwrite them here,
-- e.g.   UPDATE users SET email = 'user-' || id || '@example.com', name = 'User ' || id;
-- Candidates already in the schema: deputies.cpf and expenses.supplier_tax_id (see CLAUDE.md, rule 7).
SELECT 1;
