-- +goose Up
-- A change of email that a member asked for and that waits for the link sent
-- to the new address: one for each member at most. A new request takes the
-- place of the earlier one, whose link then no longer works. The row goes when
-- the link is used, when the member cancels, when their password changes, when
-- they are removed, and once it has run out. Nothing here says whether the
-- address can be used: that is looked at when the email is sent, and again
-- when the link is.
CREATE TABLE email_changes (
    member_id  uuid PRIMARY KEY REFERENCES members (id),
    token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
    email      text NOT NULL,
    created_at timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at timestamptz NOT NULL,
    CONSTRAINT email_changes_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '24 hours'),
    -- The stored form of an email, as for credentials and invites.
    CONSTRAINT email_changes_email_form CHECK (
        email <> '' AND char_length(email) <= 254 AND email = btrim(email)
        AND email = lower(email COLLATE "C") AND email IS NFC NORMALIZED
        AND email !~ '@([^@.]*\.)*xn--[^@]*$')
);
CREATE INDEX email_changes_expires_at_idx ON email_changes (expires_at);

CREATE TRIGGER email_changes_live_member AFTER INSERT OR UPDATE OF member_id ON email_changes
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');

-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON email_changes TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
DROP TABLE email_changes;
