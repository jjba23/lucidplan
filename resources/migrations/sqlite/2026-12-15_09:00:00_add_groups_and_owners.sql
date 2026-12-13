-- Teams, and the project a team is for.
--
-- Until now a project belonged to the instance: its audience was everyone, or
-- everyone signed in.  What that leaves out is the ordinary case -- a project
-- belongs to *these people* -- and the two questions a reader asks of one:
-- whose is it, and who is on it.  A group is a named set of accounts, and a
-- project is shared with groups rather than with one address at a time, which
-- is how a team is named once instead of six times.
--
-- The owner is one account: the person who answers for the project.  The
-- groups are the teams it is shared with.  Inside a private project, the
-- owner, the members of its groups and an operator are who may read it; the
-- permissions a write needs are unchanged -- a grant is still a grant.
CREATE TABLE "group" (
	"id"	varchar(36),
	"name"	varchar(256) NOT NULL,
	"slug"	varchar(64) NOT NULL UNIQUE,
	"created_at"	date NOT NULL,
	"updated_at"	date,
	"deleted_at"	date DEFAULT NULL,
	PRIMARY KEY("id")
);

CREATE TABLE "group_member" (
	"group_id"	varchar(36) NOT NULL,
	"user_id"	varchar(36) NOT NULL,
	PRIMARY KEY("group_id", "user_id")
);

-- Who a project is for, beyond the audience it already names.
ALTER TABLE "project" ADD COLUMN "owner_id" varchar(36);

CREATE TABLE "project_group" (
	"project_id"	varchar(36) NOT NULL,
	"group_id"	varchar(36) NOT NULL,
	PRIMARY KEY("project_id", "group_id")
);
