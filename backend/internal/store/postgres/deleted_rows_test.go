package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// What is deleted stays in its table, marked, and only the condition of each
// query keeps it out. These tests set the mark alone, without the rest of a
// deletion, so that nothing else hides the row; then every method that could
// find the row must not, and every one that could change it must leave it as
// it is.

// staysAsItIs runs fn and checks that the row is the same afterwards.
func (d testDB) staysAsItIs(t *testing.T, table string, id uuid.UUID, fn func()) {
	t.Helper()
	row := func() string {
		t.Helper()
		key := "id"
		if table == "credentials" {
			key = "member_id"
		}
		var out string
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT to_jsonb(r)::text FROM `+table+` r WHERE `+key+` = $1`, id).Scan(&out))
		return out
	}
	before := row()
	fn()
	assert.Equal(t, before, row(), "the row in %s was changed", table)
}

// refused runs each call in a transaction of its own and expects ErrNotFound.
func (d testDB) refused(t *testing.T, calls map[string]func(ctx context.Context) error) {
	t.Helper()
	for name, call := range calls {
		assert.ErrorIs(t, d.in(t, call), store.ErrNotFound, name)
	}
}

func TestARemovedMemberIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kim := d.addMember(t, "Kim", "lime")
	d.addCredential(t, kim, "kim@example.com")
	_, marker := d.device(t, kim, "kim's phone")
	token := d.addToken(t, kim, tokenHash("kim"), at)
	task, occ := d.addTask(t, store.TaskFields{Title: "Bins", Schedule: onDay, AssigneeID: &kim})
	paused, pausedOcc := d.addRepeating(t, store.TaskFields{Title: "Plants", AssigneeID: &kim})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := NewOccurrenceRepository().Close(ctx, pausedOcc.ID, store.Action{State: schedule.Done, On: tomorrow, By: &kim, At: at}); err != nil {
			return err
		}
		_, err := NewTaskRepository().Pause(ctx, paused.ID, at)
		return err
	}))
	d.exec(t, `UPDATE members SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, kim, at, sam)
	d.exec(t, `UPDATE credentials SET retired_at = $2, password_hash = NULL WHERE member_id = $1`, kim, at)

	members, credentials, tokens := NewMemberRepository(), NewCredentialRepository(), NewAgentTokenRepository()
	d.staysAsItIs(t, "members", kim, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Get":              func(ctx context.Context) error { _, err := members.Get(ctx, kim); return err },
			"GetWithHousehold": func(ctx context.Context) error { _, _, err := members.GetWithHousehold(ctx, kim); return err },
			"Hold":             func(ctx context.Context) error { return members.Hold(ctx, kim) },
			"HoldExclusive":    func(ctx context.Context) error { return members.HoldExclusive(ctx, kim) },
			"Delete":           func(ctx context.Context) error { return members.Delete(ctx, kim, sam, at) },
			"Delete, as actor": func(ctx context.Context) error { return members.Delete(ctx, sam, kim, at) },
			"UpdatePreferences": func(ctx context.Context) error {
				_, err := members.UpdatePreferences(ctx, kim, store.MemberPreferences{Language: "fr"}, at)
				return err
			},
		})
	})
	d.staysAsItIs(t, "credentials", kim, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"FindByEmail":  func(ctx context.Context) error { _, err := credentials.FindByEmail(ctx, "kim@example.com"); return err },
			"GetByMember":  func(ctx context.Context) error { _, err := credentials.GetByMember(ctx, kim); return err },
			"HoldVerifier": func(ctx context.Context) error { return credentials.HoldVerifier(ctx, kim, "$argon2id$member") },
			"SetPassword":  func(ctx context.Context) error { return credentials.SetPassword(ctx, kim, "$argon2id$new", at) },
			"the device they sign in from": func(ctx context.Context) error {
				_, err := NewDeviceRepository().FindForSignIn(ctx, "kim@example.com", [][]byte{marker}, at)
				return err
			},
		})
	})
	d.staysAsItIs(t, "agent_tokens", token.ID, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"GetByHash": func(ctx context.Context) error { _, err := tokens.GetByHash(ctx, tokenHash("kim")); return err },
			"Get":       func(ctx context.Context) error { _, err := tokens.Get(ctx, kim, token.ID); return err },
		})
	})

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := members.List(ctx)
		require.NoError(t, err)
		require.Len(t, list, 1)
		assert.Equal(t, sam, list[0].ID)
		headcount, err := NewInviteRepository().Headcount(ctx, "kim@example.com")
		require.NoError(t, err)
		assert.Equal(t, store.Headcount{People: 1}, headcount)

		listed, err := tokens.List(ctx, kim, at, at.Add(-time.Hour), 10)
		require.NoError(t, err)
		assert.Empty(t, listed)
		n, err := tokens.CountActive(ctx, kim, at)
		require.NoError(t, err)
		assert.Zero(t, n)
		n, err = tokens.CountCreatedSince(ctx, kim, at.Add(-time.Hour))
		require.NoError(t, err)
		assert.Zero(t, n)

		open, err := NewOccurrenceRepository().ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, open, 1)
		assert.Equal(t, occ.ID, open[0].ID)
		assert.Nil(t, open[0].Assignee, "the task is listed without them")
		asleep, err := NewTaskRepository().ListPaused(ctx)
		require.NoError(t, err)
		require.Len(t, asleep, 1)
		assert.Nil(t, asleep[0].Assignee)
		done, err := NewOccurrenceRepository().ListCompletions(ctx, paused.ID)
		require.NoError(t, err)
		require.Len(t, done, 1)
		assert.Nil(t, done[0].MemberID, "and so is what they did")
		return nil
	}))

	// Nothing names them again.
	assert.Equal(t, "23503", pgCode(d.in(t, func(ctx context.Context) error {
		return NewDeviceRepository().Create(ctx, store.NewDevice{ID: newID(), MemberID: kim, MarkerHash: bytes32("new"), Browser: "other", System: "other", At: at})
	})), "a device")
	assert.Equal(t, "23503", pgCode(d.in(t, func(ctx context.Context) error {
		return NewPasswordResetRepository().Create(ctx, store.PasswordReset{MemberID: kim, ExpiresAt: at.Add(time.Hour)}, resetHash("kim"), at)
	})), "a password reset")
	assert.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		_, err := NewTaskRepository().Update(ctx, task.ID, store.TaskFields{Title: "Bins", Schedule: onDay, AssigneeID: &kim}, at)
		return err
	}), store.ErrMemberNotFound, "a task")

	// Their email is free for another member.
	d.addCredential(t, d.addMember(t, "Kim again", "sky"), "kim@example.com")
}

func TestARemovedDeviceIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	device, marker := d.device(t, sam, "phone")
	d.exec(t, `UPDATE devices SET removed_at = now(), removed_by = $2, marker_hash = NULL WHERE id = $1`, device, sam)
	devices := NewDeviceRepository()
	now := time.Now()
	longAgo := now.Add(-24 * time.Hour)

	d.staysAsItIs(t, "devices", device, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Get":          func(ctx context.Context) error { _, err := devices.Get(ctx, device); return err },
			"GetForUpdate": func(ctx context.Context) error { _, err := devices.GetForUpdate(ctx, sam, device); return err },
			"Remove":       func(ctx context.Context) error { return devices.Remove(ctx, sam, device, now, longAgo) },
			"FindForSignIn": func(ctx context.Context) error {
				_, err := devices.FindForSignIn(ctx, "sam@example.com", [][]byte{marker}, longAgo)
				return err
			},
		})
		require.Error(t, d.in(t, func(ctx context.Context) error { return devices.SaveTries(ctx, device, store.Tries{Failures: 1}) }))
		require.Error(t, d.in(t, func(ctx context.Context) error {
			return devices.Rotate(ctx, device, bytes32("new"), "chrome", "linux", now, true)
		}))
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			if err := devices.Touch(ctx, device, now); err != nil {
				return err
			}
			if err := devices.Delete(ctx, []uuid.UUID{device}); err != nil {
				return err
			}
			return devices.RemoveAllBut(ctx, sam, uuid.Nil, now)
		}))
	})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		current, err := devices.Current(ctx, sam, longAgo)
		require.NoError(t, err)
		assert.Empty(t, current)
		listed, err := devices.ListForMember(ctx, sam, now, longAgo, longAgo)
		require.NoError(t, err)
		assert.Empty(t, listed)
		live, err := devices.LiveMarkers(ctx, [][]byte{marker}, longAgo)
		require.NoError(t, err)
		assert.Empty(t, live)
		n, err := devices.DeleteStale(ctx, now.Add(time.Hour), 10)
		require.NoError(t, err)
		assert.Zero(t, n)
		return nil
	}))
}

func TestAWithdrawnInviteIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	invites := NewInviteRepository()
	invite := d.addInvite(t, "kim@example.com", inviteHash("used"))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := invites.Propose(ctx, invite.ID, inviteHash("pending"), at, at.Add(time.Hour))
		return err
	}))
	d.exec(t, `UPDATE invites SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, invite.ID, at, sam)

	d.staysAsItIs(t, "invites", invite.ID, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Get":                       func(ctx context.Context) error { _, err := invites.Get(ctx, invite.ID); return err },
			"Delete":                    func(ctx context.Context) error { return invites.Delete(ctx, invite.ID, sam, at) },
			"FindByToken":               func(ctx context.Context) error { _, err := invites.FindByToken(ctx, inviteHash("used")); return err },
			"FindByToken, pending link": func(ctx context.Context) error { _, err := invites.FindByToken(ctx, inviteHash("pending")); return err },
			"Use":                       func(ctx context.Context) error { _, err := invites.Use(ctx, invite.ID, inviteHash("used")); return err },
			"Use, pending link": func(ctx context.Context) error {
				_, err := invites.Use(ctx, invite.ID, inviteHash("pending"))
				return err
			},
			"Propose": func(ctx context.Context) error {
				_, err := invites.Propose(ctx, invite.ID, inviteHash("again"), at, at.Add(time.Hour))
				return err
			},
		})
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			promoted, err := invites.Promote(ctx, invite.ID, inviteHash("pending"))
			require.NoError(t, err)
			assert.False(t, promoted)
			marked, err := invites.FailResend(ctx, invite.ID, inviteHash("pending"))
			require.NoError(t, err)
			assert.False(t, marked)
			return nil
		}))
	})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := invites.List(ctx)
		require.NoError(t, err)
		assert.Empty(t, list)
		headcount, err := invites.Headcount(ctx, "kim@example.com")
		require.NoError(t, err)
		assert.Equal(t, store.Headcount{People: 1}, headcount)
		return nil
	}))
	d.addInvite(t, "kim@example.com", inviteHash("another")) // the email can be invited again
}

func TestADeletedPlaceIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	home := d.home(t)
	gone := d.addRoom(t, "Garage")
	inside := d.addPlace(t, gone.ID, "Shelf").ID
	kept := d.addRoom(t, "Kitchen")
	d.exec(t, `UPDATE places SET deleted_at = $1, deleted_by = $2 WHERE id = ANY ($3)`, at, sam, []uuid.UUID{gone.ID, inside})
	places := NewPlaceRepository()

	d.staysAsItIs(t, "places", gone.ID, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Rename": func(ctx context.Context) error { _, err := places.Rename(ctx, gone.ID, "Hall", "hall", at); return err },
			"Move":   func(ctx context.Context) error { _, err := places.Move(ctx, gone.ID, kept.ID, at); return err },
			"Delete": func(ctx context.Context) error { return places.Delete(ctx, gone.ID, sam, at) },
			"RoomOf": func(ctx context.Context) error { _, err := places.RoomOf(ctx, gone.ID); return err },
		})
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			return places.Reorder(ctx, home, []uuid.UUID{kept.ID, gone.ID}, at)
		}))
	})
	d.staysAsItIs(t, "places", inside, func() {
		require.NoError(t, d.in(t, func(ctx context.Context) error { return places.Delete(ctx, kept.ID, sam, at) }))
	})
	assert.Empty(t, d.roomNames(t))
	d.addRoom(t, "Garage") // its name is free
	assert.Equal(t, []string{"Garage"}, d.roomNames(t))
}

// Deleting a place moves up what is inside it, and further what comes after
// it: neither moves a place that was deleted before.
func TestDeletingAPlaceLeavesThePlacesDeletedBeforeAlone(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kitchen := d.addRoom(t, "Kitchen")
	after := d.addRoom(t, "Garage").ID
	inside := d.addPlace(t, kitchen.ID, "Old cupboard").ID
	for _, name := range []string{"Cupboard", "Drawer", "Fridge"} {
		d.addPlace(t, kitchen.ID, name)
	}
	d.exec(t, `UPDATE places SET deleted_at = $1, deleted_by = $2 WHERE id = ANY ($3)`, at, sam, []uuid.UUID{after, inside})

	d.staysAsItIs(t, "places", inside, func() {
		d.staysAsItIs(t, "places", after, func() {
			require.NoError(t, d.in(t, func(ctx context.Context) error {
				return NewPlaceRepository().Delete(ctx, kitchen.ID, sam, at.Add(time.Hour))
			}))
		})
	})
	assert.Equal(t, []string{"Cupboard", "Drawer", "Fridge"}, d.roomNames(t))
}

func TestADeletedItemIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	home, room := d.home(t), d.addRoom(t, "Garage")
	items := NewItemRepository()
	item := store.Item{ID: newID(), PlaceID: room.ID, Name: "Drill", NameKey: "drill", Quantity: number(0), Minimum: number(1), ExpiresOn: tomorrow}
	require.NoError(t, d.in(t, func(ctx context.Context) error { _, err := items.Create(ctx, item, at); return err }))
	d.exec(t, `UPDATE items SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, item.ID, at, sam)

	d.staysAsItIs(t, "items", item.ID, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Get":            func(ctx context.Context) error { _, err := items.Get(ctx, item.ID); return err },
			"Update":         func(ctx context.Context) error { _, err := items.Update(ctx, item, at); return err },
			"Move":           func(ctx context.Context) error { _, err := items.Move(ctx, item.ID, home, at); return err },
			"ChangeQuantity": func(ctx context.Context) error { _, err := items.ChangeQuantity(ctx, item.ID, 1, at); return err },
			"Delete":         func(ctx context.Context) error { return items.Delete(ctx, item.ID, sam, at) },
		})
		require.NoError(t, d.in(t, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, room.ID, sam, at) }))
	})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		n, err := items.Count(ctx)
		require.NoError(t, err)
		assert.Zero(t, n)
		names, err := items.Names(ctx)
		require.NoError(t, err)
		assert.Empty(t, names)
		in, err := items.ListIn(ctx, room.ID, store.ItemPosition{}, 10)
		require.NoError(t, err)
		expiring, err := items.ListExpiring(ctx, tomorrow, 10)
		require.NoError(t, err)
		low, err := items.ListLow(ctx, 10)
		require.NoError(t, err)
		assert.Empty(t, append(append(in, expiring...), low...))
		return nil
	}))
}

// Deleting a task closes what it has open first; here it is still open, and
// yet neither the task nor its occurrence shows. GetOccurrence alone still
// reads the occurrence (TestTheOccurrencesOfADeletedTaskAreLeftAlone).
func TestADeletedTaskIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	task, occ := d.addTask(t, store.TaskFields{Title: "Bins", Schedule: onDay})
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	done := store.Action{State: schedule.Done, On: tomorrow, By: &sam, At: at}
	paused, pausedOcc := d.addRepeating(t, store.TaskFields{Title: "Plants"})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := occurrences.Close(ctx, pausedOcc.ID, done); err != nil {
			return err
		}
		_, err := tasks.Pause(ctx, paused.ID, at)
		return err
	}))
	d.exec(t, `UPDATE tasks SET deleted_at = $1, deleted_by = $2`, at, sam)

	d.staysAsItIs(t, "tasks", task.ID, func() {
		d.refused(t, map[string]func(ctx context.Context) error{
			"Get":          func(ctx context.Context) error { _, err := tasks.Get(ctx, task.ID); return err },
			"GetForUpdate": func(ctx context.Context) error { _, err := tasks.GetForUpdate(ctx, task.ID); return err },
			"Update": func(ctx context.Context) error {
				_, err := tasks.Update(ctx, task.ID, store.TaskFields{Title: "x", Schedule: noDate}, at)
				return err
			},
			"Pause":   func(ctx context.Context) error { _, err := tasks.Pause(ctx, task.ID, at); return err },
			"Resume":  func(ctx context.Context) error { _, err := tasks.Resume(ctx, task.ID); return err },
			"Delete":  func(ctx context.Context) error { return tasks.Delete(ctx, task.ID, sam, at) },
			"GetOpen": func(ctx context.Context) error { _, err := occurrences.GetOpen(ctx, task.ID); return err },
			"Latest":  func(ctx context.Context) error { _, err := occurrences.Latest(ctx, task.ID); return err },
		})
	})
	d.staysAsItIs(t, "occurrences", occ.ID, func() {
		assert.ErrorIs(t, d.in(t, func(ctx context.Context) error { return occurrences.Close(ctx, occ.ID, done) }), store.ErrOccurrenceNotOpen)
	})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		n, err := tasks.CountOpen(ctx)
		require.NoError(t, err)
		assert.Zero(t, n)
		open, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		assert.Empty(t, open)
		asleep, err := tasks.ListPaused(ctx)
		require.NoError(t, err)
		assert.Empty(t, asleep)
		n, err = tasks.CountPaused(ctx)
		require.NoError(t, err)
		assert.Zero(t, n)
		completions, err := occurrences.ListCompletions(ctx, paused.ID)
		require.NoError(t, err)
		assert.Empty(t, completions)
		return nil
	}))
}
