-- Pictures. The row of a picture goes with its place or item (a trigger), so
-- none here belongs to a deleted one.

-- name: CountPictures :one
SELECT count(*) FROM pictures;

-- name: GetPicture :one
SELECT * FROM pictures WHERE id = $1;

-- name: ListPlacePictures :many
SELECT * FROM pictures WHERE place_id IS NOT NULL;

-- name: ListItemPictures :many
SELECT * FROM pictures WHERE item_id = ANY (@item_ids::uuid[]);

-- name: CreatePicture :exec
INSERT INTO pictures (id, place_id, item_id, storage_key, width, height, created_at)
VALUES (@id, @place_id, @item_id, @storage_key, @width, @height, @created_at);

-- name: DeletePlacePicture :execrows
DELETE FROM pictures WHERE place_id = @place_id::uuid;

-- name: DeleteItemPicture :execrows
DELETE FROM pictures WHERE item_id = @item_id::uuid;

-- The list of files to erase from the picture store.

-- name: PlanPicture :execrows
-- Nothing for the key of a picture that exists: its files must not be erased.
INSERT INTO picture_erasures (storage_key, due_at)
SELECT @storage_key, @due_at
WHERE NOT EXISTS (SELECT 1 FROM pictures WHERE pictures.storage_key = @storage_key);

-- name: AbandonPicture :exec
UPDATE picture_erasures SET due_at = @due_at WHERE storage_key = @storage_key AND NOT erasing;

-- name: TakePictureErasures :many
-- The files that are due. They are due again later, further apart each time,
-- until FinishPictureErasure.
WITH due AS (
    SELECT p.storage_key FROM picture_erasures p WHERE p.due_at <= @at::timestamptz
    ORDER BY p.due_at, p.storage_key
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
UPDATE picture_erasures AS e SET erasing = true, attempts = least(e.attempts + 1, 1000),
    due_at = sqlc.arg(at)::timestamptz + (2 ^ least(e.attempts, 8)) * interval '1 minute'
FROM due WHERE e.storage_key = due.storage_key
RETURNING e.storage_key;

-- name: FinishPictureErasure :exec
DELETE FROM picture_erasures WHERE storage_key = $1 AND erasing;
