-- what the admin sign-in's cookies and form tokens are signed with (v1.11.2, Lib\Security::key()),
-- made by the web panel at the first visit
CREATE TABLE IF NOT EXISTS secrets (
  name text PRIMARY KEY,
  value text NOT NULL
);
