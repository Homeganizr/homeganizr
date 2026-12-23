-- Pictures (00030_pictures.sql). The first ones run inside the transactor's
-- household transaction and name the household themselves; row-level security
-- enforces the same rule a second time.

-- name: CountPictures :one
SELECT count(*) FROM pictures WHERE household_id = $1;

-- name: GetPicture :one
SELECT * FROM pictures WHERE household_id = $1 AND id = $2;

-- name: ListPlacePictures :many
SELECT * FROM pictures WHERE household_id = $1 AND place_id IS NOT NULL;

-- name: ListItemPictures :many
SELECT * FROM pictures WHERE household_id = @household_id AND item_id = ANY (@item_ids::uuid[]);

-- name: CreatePicture :exec
INSERT INTO pictures (id, household_id, place_id, item_id, storage_key, width, height, created_at)
VALUES (@id, @household_id, @place_id, @item_id, @storage_key, @width, @height, @created_at);

-- name: DeletePlacePicture :execrows
DELETE FROM pictures WHERE household_id = $1 AND place_id = @place_id::uuid;

-- name: DeleteItemPicture :execrows
DELETE FROM pictures WHERE household_id = $1 AND item_id = @item_id::uuid;

-- The list of files to erase belongs to no household: these run in an identity
-- transaction, and know nothing but the names of files.

-- name: PlanPicture :exec
SELECT public.plan_picture(@storage_key::text, @due_at::timestamptz);

-- name: AbandonPicture :exec
SELECT public.abandon_picture(@storage_key::text, @due_at::timestamptz);

-- name: TakePictureErasures :many
SELECT public.take_picture_erasures(@at::timestamptz, @most::integer)::text AS storage_key;

-- name: FinishPictureErasure :exec
SELECT public.picture_erased(@storage_key::text);
