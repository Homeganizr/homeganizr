-- +goose Up
-- Placeholder so goose and sqlc have a schema to work with; real tables come later.
CREATE TABLE app_meta (
    key   text PRIMARY KEY,
    value text NOT NULL
);

-- +goose Down
DROP TABLE app_meta;
