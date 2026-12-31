-- +goose Up
-- A member who is removed, or who deletes their account, leaves nothing that
-- says who they were. Their row stays, emptied, for what refers to it. How they
-- signed in, their devices and their agent tokens are deleted with everything
-- else that was theirs (MemberRepository.Delete). This does the same for those
-- who were removed before. It cannot be undone.

-- The invites to an address that a removed member had, unless the owner sent
-- one since. The withdrawn ones all go: a member can have changed their email
-- after they joined, so nothing says which of them was theirs, and the app never
-- reads one. An invite sent again since, but whose email was refused, goes too:
-- nothing says when that was tried.
DELETE FROM invites AS i
WHERE (i.deleted_at IS NOT NULL AND EXISTS (SELECT 1 FROM members WHERE deleted_at IS NOT NULL))
    OR EXISTS (SELECT 1 FROM credentials AS c
        WHERE c.email = i.email AND c.retired_at >= coalesce(i.next_sent_at, i.sent_at));
-- A member can have asked for that address before the other one was removed.
-- Their link could not work.
DELETE FROM email_changes AS e USING credentials AS c WHERE c.email = e.email AND c.retired_at >= e.created_at;
DELETE FROM credentials WHERE retired_at IS NOT NULL;
DELETE FROM agent_tokens USING members WHERE members.id = agent_tokens.member_id AND members.deleted_at IS NOT NULL;
-- With the sessions on them.
DELETE FROM devices USING members WHERE members.id = devices.member_id AND members.deleted_at IS NOT NULL;

ALTER TABLE members DROP CONSTRAINT members_name_check;
UPDATE members SET name = '', colour = 'magenta', language = 'en', time_format = NULL WHERE deleted_at IS NOT NULL;
-- Only a removed member has no name, and they never have one.
ALTER TABLE members ADD CONSTRAINT members_name_check
    CHECK (char_length(name) <= 80 AND (name = '') = (deleted_at IS NOT NULL));

-- A credential is now there or not: none is kept, retired. The constraint and
-- the index that name the column go with it.
ALTER TABLE credentials DROP COLUMN retired_at;
ALTER TABLE credentials ALTER COLUMN password_hash SET NOT NULL;
CREATE UNIQUE INDEX credentials_email_key ON credentials (email);

-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT DELETE ON credentials, agent_tokens TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
-- What was erased does not come back: a removed member gets a name that says
-- nothing, since the constraint asks for one.
-- +goose StatementBegin
DO $$
BEGIN
    EXECUTE format('REVOKE DELETE ON credentials, agent_tokens FROM %I', current_setting('homeganizr.app_role'));
END
$$;
-- +goose StatementEnd
DROP INDEX credentials_email_key;
ALTER TABLE credentials ALTER COLUMN password_hash DROP NOT NULL;
ALTER TABLE credentials ADD COLUMN retired_at timestamptz,
    ADD CONSTRAINT credentials_retirement_shape CHECK ((retired_at IS NULL) = (password_hash IS NOT NULL));
CREATE UNIQUE INDEX credentials_email_key ON credentials (email) WHERE retired_at IS NULL;
ALTER TABLE members DROP CONSTRAINT members_name_check;
UPDATE members SET name = 'Former member' WHERE deleted_at IS NOT NULL;
ALTER TABLE members ADD CONSTRAINT members_name_check CHECK (char_length(name) BETWEEN 1 AND 80);
