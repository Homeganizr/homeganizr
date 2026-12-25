package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// DeviceRepository stores remembered devices.
type DeviceRepository struct{}

func NewDeviceRepository() *DeviceRepository { return &DeviceRepository{} }

func (r *DeviceRepository) FindForSignIn(ctx context.Context, email string, markerHashes [][]byte, after time.Time) (store.Device, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Device{}, err
	}
	d, err := q.FindDeviceForSignIn(ctx, gen.FindDeviceForSignInParams{Email: email, MarkerHashes: markerHashes, After: after})
	if err != nil {
		return store.Device{}, notFound(err)
	}
	return deviceFromRow(gen.GetDeviceRow(d)), nil
}

func (r *DeviceRepository) Get(ctx context.Context, id uuid.UUID) (store.Device, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Device{}, err
	}
	d, err := q.GetDevice(ctx, id)
	if err != nil {
		return store.Device{}, notFound(err)
	}
	return deviceFromRow(d), nil
}

func (r *DeviceRepository) GetForUpdate(ctx context.Context, memberID, id uuid.UUID) (store.Device, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Device{}, err
	}
	d, err := q.GetDeviceForUpdate(ctx, gen.GetDeviceForUpdateParams{MemberID: memberID, ID: id})
	if err != nil {
		return store.Device{}, notFound(err)
	}
	return deviceFromRow(gen.GetDeviceRow(d)), nil
}

func (r *DeviceRepository) SaveTries(ctx context.Context, id uuid.UUID, t store.Tries) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.SaveDeviceTries(ctx, gen.SaveDeviceTriesParams{
		ID: id, Failures: clampInt32(t.Failures), Level: clampInt32(t.Level),
		BlockedUntil: t.BlockedUntil, LastFailureAt: t.LastFailureAt, CountingSince: t.CountingSince,
	}))
}

func (r *DeviceRepository) Create(ctx context.Context, d store.NewDevice) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreateDevice(ctx, gen.CreateDeviceParams{
		ID: d.ID, MemberID: d.MemberID, MarkerHash: d.MarkerHash, Browser: d.Browser, System: d.System, CreatedAt: d.At,
	})
}

func (r *DeviceRepository) Rotate(ctx context.Context, id uuid.UUID, markerHash []byte, browser, system string, at time.Time, clearTries bool) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.RotateDevice(ctx, gen.RotateDeviceParams{
		ID: id, MarkerHash: markerHash, Browser: browser, System: system, LastUsedAt: at, ClearTries: clearTries,
	}))
}

func (r *DeviceRepository) Touch(ctx context.Context, id uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.TouchDevice(ctx, gen.TouchDeviceParams{ID: id, LastUsedAt: at})
}

func (r *DeviceRepository) Current(ctx context.Context, memberID uuid.UUID, after time.Time) ([]store.DeviceRef, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListCurrentDevices(ctx, gen.ListCurrentDevicesParams{MemberID: memberID, LastUsedAt: after})
	if err != nil {
		return nil, err
	}
	out := make([]store.DeviceRef, len(rows))
	for i, row := range rows {
		out[i] = store.DeviceRef(row)
	}
	return out, nil
}

func (r *DeviceRepository) Lock(ctx context.Context, ids []uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.LockDevices(ctx, ids)
	return err
}

func (r *DeviceRepository) LiveMarkers(ctx context.Context, hashes [][]byte, after time.Time) ([][]byte, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	return q.LiveMarkerHashes(ctx, gen.LiveMarkerHashesParams{Hashes: hashes, After: after})
}

func (r *DeviceRepository) Delete(ctx context.Context, ids []uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.DeleteDevices(ctx, ids)
}

func (r *DeviceRepository) EndSessions(ctx context.Context, ids []uuid.UUID) ([]store.EndedSession, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.DeleteSessionsOfDevices(ctx, ids)
	if err != nil {
		return nil, err
	}
	out := make([]store.EndedSession, len(rows))
	for i, row := range rows {
		out[i] = store.EndedSession(row)
	}
	return out, nil
}

func (r *DeviceRepository) ListForMember(ctx context.Context, memberID uuid.UUID, now, after, bornAfter time.Time) ([]store.DeviceListing, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListMemberDevices(ctx, gen.ListMemberDevicesParams{Now: now, BornAfter: bornAfter, MemberID: memberID, After: after})
	if err != nil {
		return nil, err
	}
	out := make([]store.DeviceListing, len(rows))
	for i, row := range rows {
		out[i] = store.DeviceListing(row)
	}
	return out, nil
}

func (r *DeviceRepository) Remove(ctx context.Context, memberID, id uuid.UUID, at, after time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.RemoveDevice(ctx, gen.RemoveDeviceParams{At: at, MemberID: memberID, ID: id, After: after}))
}

func (r *DeviceRepository) RemoveAllBut(ctx context.Context, memberID, keep uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.RemoveDevicesOfMember(ctx, gen.RemoveDevicesOfMemberParams{At: at, Actor: memberID, Keep: idToPG(keep), MemberID: memberID})
}

func (r *DeviceRepository) DeleteStale(ctx context.Context, unusedSince time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteStaleDevices(ctx, gen.DeleteStaleDevicesParams{UnusedSince: unusedSince, Most: clampInt32(limit)})
}

func deviceFromRow(d gen.GetDeviceRow) store.Device {
	return store.Device{
		ID: d.ID, MemberID: d.MemberID, MarkerHash: d.MarkerHash, Browser: d.Browser, System: d.System, LastUsedAt: d.LastUsedAt,
		Tries: store.Tries{
			Failures: int(d.Failures), Level: int(d.Level),
			BlockedUntil: d.BlockedUntil, LastFailureAt: d.LastFailureAt, CountingSince: d.CountingSince,
		},
	}
}

// clampInt32 keeps a count within the range of the database's integer.
func clampInt32(n int) int32 {
	return int32(max(0, min(n, 1<<31-1))) //nolint:gosec // clamped to the int32 range just above
}

// idToPG is NULL for uuid.Nil.
func idToPG(id uuid.UUID) *uuid.UUID {
	if id == uuid.Nil {
		return nil
	}
	return &id
}
