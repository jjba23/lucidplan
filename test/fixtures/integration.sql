-- lucidplan - free and open project management for everyone
--
-- SPDX-License-Identifier: MIT
-- Copyright © Josep Bigorra <jjbigorra@gmail.com>

-- What the integration suite reads: one project with one ticket in it.
--
-- The suite asks a running server for pages, and a page that lists nothing is
-- a page that proves nothing -- a project read out of the database is what
-- tells a backlog from a 404 that happened to have the right status.  The rows
-- are written after the migrations have made the schema, so a column added by
-- a later migration does not have to be named here.
--
-- The ids are fixed so that a failure can say which row it read, and the
-- human ids are the addresses the pages are asked for:
-- `/tickets/integration-fixture'.

INSERT INTO project (id, human_id, title, created_at, url, vcs_url, description)
VALUES ('11111111-2222-3333-4444-555555555555',
        'integration-fixture',
        'Integration Fixture',
        datetime('now'),
        'https://example.org/fixture',
        'https://example.org/fixture.git',
        'A project the integration suite reads.');

-- `human_id' is the number a ticket is addressed by, and it is not filled in by
-- this table's own default, so it is written here for the same reason.
INSERT INTO ticket (human_id, id, project_id, title, description,
                    ticket_status, ticket_type, created_at, priority)
VALUES (1,
        '66666666-7777-8888-9999-000000000000',
        '11111111-2222-3333-4444-555555555555',
        'A fixture ticket',
        'Read by the suite.',
        'todo',
        'task',
        datetime('now'),
        1);
