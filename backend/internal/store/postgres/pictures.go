package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// PictureRepository stores the pictures of the transaction's household. It
// takes its queries from the household transaction in the context
// (Transactor.Do).
type PictureRepository struct{}

func NewPictureRepository() *PictureRepository { return &PictureRepository{} }

func (r *PictureRepository) Count(ctx context.Context) (int, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountPictures(ctx, household)
	return int(n), err
}

func (r *PictureRepository) Get(ctx context.Context, id uuid.UUID) (store.Picture, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Picture{}, err
	}
	row, err := q.GetPicture(ctx, gen.GetPictureParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Picture{}, notFound(err)
	}
	return pictureFromRow(row), nil
}

func (r *PictureRepository) OfPlaces(ctx context.Context) (map[uuid.UUID]store.Picture, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListPlacePictures(ctx, household)
	if err != nil {
		return nil, err
	}
	pictures := make(map[uuid.UUID]store.Picture, len(rows))
	for _, row := range rows {
		p := pictureFromRow(row)
		pictures[p.Of.PlaceID] = p
	}
	return pictures, nil
}

func (r *PictureRepository) OfItems(ctx context.Context, items []uuid.UUID) (map[uuid.UUID]store.Picture, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListItemPictures(ctx, gen.ListItemPicturesParams{HouseholdID: household, ItemIds: items})
	if err != nil {
		return nil, err
	}
	pictures := make(map[uuid.UUID]store.Picture, len(rows))
	for _, row := range rows {
		p := pictureFromRow(row)
		pictures[p.Of.ItemID] = p
	}
	return pictures, nil
}

func (r *PictureRepository) Create(ctx context.Context, p store.Picture, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	err = q.CreatePicture(ctx, gen.CreatePictureParams{
		ID: p.ID, HouseholdID: household, PlaceID: idToPG(p.Of.PlaceID), ItemID: idToPG(p.Of.ItemID), StorageKey: p.StorageKey,
		Width: int32(p.Width), Height: int32(p.Height), CreatedAt: at, //nolint:gosec // the table refuses more than 1,600
	})
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.ConstraintName {
		case "pictures_current_thing":
			return store.ErrPictureThingNotFound
		case "pictures_planned_files":
			return store.ErrPictureFilesGone
		}
	}
	return err
}

func (r *PictureRepository) Remove(ctx context.Context, of store.PictureOf) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	var removed int64
	if of.PlaceID != uuid.Nil {
		removed, err = q.DeletePlacePicture(ctx, gen.DeletePlacePictureParams{HouseholdID: household, PlaceID: of.PlaceID})
	} else {
		removed, err = q.DeleteItemPicture(ctx, gen.DeleteItemPictureParams{HouseholdID: household, ItemID: of.ItemID})
	}
	return removed > 0, err
}

func pictureFromRow(row gen.Picture) store.Picture {
	p := store.Picture{ID: row.ID, StorageKey: row.StorageKey, Width: int(row.Width), Height: int(row.Height)}
	if row.PlaceID != nil {
		p.Of.PlaceID = *row.PlaceID
	}
	if row.ItemID != nil {
		p.Of.ItemID = *row.ItemID
	}
	return p
}

// idToPG is NULL for uuid.Nil.
func idToPG(id uuid.UUID) *uuid.UUID {
	if id == uuid.Nil {
		return nil
	}
	return &id
}

// PictureErasureRepository keeps the list of picture files to erase. It takes
// its queries from the identity transaction in the context
// (IdentityTransactor.Do), and reaches the list through the functions of
// 00030_pictures.sql alone.
type PictureErasureRepository struct{}

func NewPictureErasureRepository() *PictureErasureRepository { return &PictureErasureRepository{} }

func (r *PictureErasureRepository) Plan(ctx context.Context, key string, due time.Time) error {
	tx, err := identityTx(ctx)
	if err != nil {
		return err
	}
	return gen.New(tx).PlanPicture(ctx, gen.PlanPictureParams{StorageKey: key, DueAt: due})
}

func (r *PictureErasureRepository) Abandon(ctx context.Context, key string, due time.Time) error {
	tx, err := identityTx(ctx)
	if err != nil {
		return err
	}
	return gen.New(tx).AbandonPicture(ctx, gen.AbandonPictureParams{StorageKey: key, DueAt: due})
}

func (r *PictureErasureRepository) Take(ctx context.Context, at time.Time, limit int) ([]string, error) {
	tx, err := identityTx(ctx)
	if err != nil {
		return nil, err
	}
	return gen.New(tx).TakePictureErasures(ctx, gen.TakePictureErasuresParams{At: at, Most: int32(limit)}) //nolint:gosec // the service's constant
}

func (r *PictureErasureRepository) Erased(ctx context.Context, key string) error {
	tx, err := identityTx(ctx)
	if err != nil {
		return err
	}
	return gen.New(tx).FinishPictureErasure(ctx, key)
}
