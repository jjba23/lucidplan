-- lucidplan - free and open project management for everyone
--
-- SPDX-License-Identifier: MIT
-- Copyright © Josep Bigorra <jjbigorra@gmail.com>

-- What the integration suite reads: one project with one ticket in it, and one
-- reader to sign in as.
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

-- Two more projects, quieter than the instance: one whose backlog is for the
-- people signed in, and one that is not listed at all.  Each has a ticket,
-- because a backlog that holds nothing proves nothing about who may read it.
INSERT INTO project (id, human_id, title, created_at, url, vcs_url,
                     description, visibility)
VALUES ('22222222-3333-4444-5555-666666666666',
        'backlog-fixture',
        'Backlog Fixture',
        datetime('now'),
        'https://example.org/backlog',
        'https://example.org/backlog.git',
        'A project whose backlog is for the people signed in.',
        'backlog-private'),
       ('33333333-4444-5555-6666-777777777777',
        'private-fixture',
        'Private Fixture',
        datetime('now'),
        'https://example.org/private',
        'https://example.org/private.git',
        'A project nobody signed out should know exists.',
        'private');

INSERT INTO ticket (human_id, id, project_id, title, description,
                    ticket_status, ticket_type, created_at, priority)
VALUES (1,
        '77777777-8888-9999-0000-111111111111',
        '22222222-3333-4444-5555-666666666666',
        'A fixture ticket',
        'Read by the suite.',
        'todo',
        'task',
        datetime('now'),
        1),
       (1,
        '88888888-9999-0000-1111-222222222222',
        '33333333-4444-5555-6666-777777777777',
        'A fixture ticket',
        'Read by the suite.',
        'todo',
        'task',
        datetime('now'),
        1);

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

-- A team, so that a project can be shared with people rather than with
-- addresses, and the two projects that prove what sharing means: one whose
-- audience is the team, and one whose owner is a single account.
INSERT INTO "group" (id, name, slug, created_at)
VALUES ('dddddddd-0000-4444-8888-000000000000',
        'Fixture Platform',
        'fixture-platform',
        datetime('now'));

INSERT INTO group_member (group_id, user_id)
VALUES ('dddddddd-0000-4444-8888-000000000000',
        '99999999-0000-4444-8888-000000000000');

INSERT INTO project (id, human_id, title, created_at, url, vcs_url,
                     description, visibility, owner_id)
VALUES ('44444444-5555-6666-7777-888888888888',
        'shared-fixture',
        'Shared Fixture',
        datetime('now'),
        'https://example.org/shared',
        'https://example.org/shared.git',
        'A private project shared with a team.',
        'private',
        '');
INSERT INTO project_group (project_id, group_id)
VALUES ('44444444-5555-6666-7777-888888888888',
        'dddddddd-0000-4444-8888-000000000000');

INSERT INTO project (id, human_id, title, created_at, url, vcs_url,
                     description, visibility, owner_id)
VALUES ('55555555-6666-7777-8888-999999999999',
        'owned-fixture',
        'Owned Fixture',
        datetime('now'),
        'https://example.org/owned',
        'https://example.org/owned.git',
        'A private project with an owner and no team.',
        'private',
        'eeeeeeee-0000-4444-8888-000000000000');

-- The reader the sign-in reading signs in as.  The row keeps the SHA-256 of
-- `hunter2' with the salt `s3salt' -- the pair `test/veritas/unit/credentials-
-- spec.scm' reads, written here out of band -- so the password the suite types
-- is the one this row was written with, and `password-matches?' is what puts
-- the two together.  `permissions' is read with `eval-string', and a user the
-- application creates is written as `~s' of the list in a quasiquote, so it is
-- that same shape here.
INSERT INTO "user" (id, username, email, password, salt, permissions)
VALUES ('99999999-0000-4444-8888-000000000000',
        'Fixture Reader',
        'reader@example.org',
        '6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8',
        's3salt',
        '`(lucidplan:ticket-create)');

-- Three more, because a reading that changes an account must not change the
-- account another reading signs in as: an operator that may manage accounts,
-- an account that changes its own password, and one an operator closes.  The
-- password and its salt are the same pair as the reader's.
INSERT INTO "user" (id, username, email, password, salt, permissions)
VALUES ('aaaaaaaa-0000-4444-8888-000000000000',
        'Fixture Operator',
        'operator@example.org',
        '6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8',
        's3salt',
        '`(lucidplan:modify-permissions lucidplan:ticket-create)'),
       ('bbbbbbbb-0000-4444-8888-000000000000',
        'Fixture Hobby',
        'hobby@example.org',
        '6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8',
        's3salt',
        '`(lucidplan:ticket-create)'),
       ('cccccccc-0000-4444-8888-000000000000',
        'Fixture Temp',
        'temp@example.org',
        '6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8',
        's3salt',
        '`(lucidplan:ticket-create)'),
       -- The account the owned project belongs to.  It is its own account
       -- because the reading that owns a project must not share an account
       -- with a reading that changes a password or closes one.
       ('eeeeeeee-0000-4444-8888-000000000000',
        'Fixture Owner',
        'owner@example.org',
        '6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8',
        's3salt',
        '`(lucidplan:ticket-create)');
