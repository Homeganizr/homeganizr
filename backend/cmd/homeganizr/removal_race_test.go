package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// removeDuring removes member from household as MembershipService.RemoveMember
// does (the household's tasks lock, the rows of the tasks that name the
// member, then the member's row), in a transaction of its own. While that
// removal holds its locks, uncommitted, write runs; once write waits for a
// lock, the removal commits, and write's answer is returned.
func (s appStack) removeDuring(t *testing.T, household, member string, write func() *httptest.ResponseRecorder) *httptest.ResponseRecorder {
	t.Helper()
	ctx := t.Context()
	tx, err := s.admin.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.tasks:' || $1::text, 0))`, household)
	require.NoError(t, err)
	_, err = tx.Exec(ctx, `SELECT t.id FROM tasks t WHERE t.household_id = $1 AND t.assignee_id = $2
		ORDER BY t.id FOR UPDATE OF t`, household, member)
	require.NoError(t, err)
	tag, err := tx.Exec(ctx, `DELETE FROM members WHERE household_id = $1 AND id = $2`, household, member)
	require.NoError(t, err)
	require.EqualValues(t, 1, tag.RowsAffected())

	answer := make(chan *httptest.ResponseRecorder, 1)
	go func() { answer <- write() }()
	require.Eventually(t, func() bool {
		var waiting int
		err := s.admin.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity
			WHERE datname = current_database() AND wait_event_type = 'Lock' AND pid <> pg_backend_pid()`).Scan(&waiting)
		return err == nil && waiting > 0
	}, 5*time.Second, 5*time.Millisecond, "the write waits for the removal")
	require.NoError(t, tx.Commit(ctx))
	select {
	case rec := <-answer:
		return rec
	case <-time.After(10 * time.Second):
		t.Fatal("the write did not finish after the removal")
		return nil
	}
}

// A write that races the owner removing a member waits for the removal and
// then gets a truthful refusal: never a server failure, and never a row that
// names a member who no longer exists.
func TestWritesRacingTheRemovalOfAMember(t *testing.T) {
	type race struct {
		s         appStack
		ada, kim  tasksAPI
		household string
		kimID     string
		task      taskView // Ada's, given to nobody
		open      string   // its open occurrence
	}
	setUp := func(t *testing.T) race {
		t.Helper()
		s := newAppStack(t, appConfig(testHTTPConfig()))
		adaCookie := s.createHousehold(t, "ada@example.com", "en")
		owner := membersAPI{s, adaCookie}
		kimCookie, kimMe := s.inviteMember(t, owner, "Kim", "kim@example.com")
		r := race{s: s, ada: tasksAPI{s, adaCookie}, kim: tasksAPI{s, kimCookie},
			household: kimMe.Household.Id.String(), kimID: kimMe.Member.Id.String()}
		r.task = r.ada.create(t, taskBody(t, "Bins", "noDate", "", nil))
		for _, row := range r.ada.now(t).AnyTime {
			if row.TaskID == r.task.ID {
				r.open = row.OccurrenceID
			}
		}
		require.NotEmpty(t, r.open)
		return r
	}
	// noRowNamesKim checks that nothing names the removed member.
	noRowNamesKim := func(t *testing.T, r race) {
		t.Helper()
		var n int
		require.NoError(t, r.s.admin.QueryRow(t.Context(),
			`SELECT (SELECT count(*) FROM occurrences WHERE acted_by = $1) + (SELECT count(*) FROM tasks WHERE assignee_id = $1)
			 + (SELECT count(*) FROM sessions WHERE member_id = $1)`, r.kimID).Scan(&n))
		assert.Zero(t, n)
	}

	for _, action := range []string{"complete", "discard"} {
		t.Run("the removed member's "+action+" of a task the removal did not lock", func(t *testing.T) {
			r := setUp(t)
			rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
				return r.kim.do(t, http.MethodPost, occurrencePath(r.open, action), "")
			})
			requireRefusal(t, rec, http.StatusUnauthorized, "not_signed_in")
			assert.Len(t, r.ada.now(t).AnyTime, 1, "the occurrence is still open")
			noRowNamesKim(t, r)
			assert.Empty(t, r.s.logs.Find("handler failed"))
		})
	}

	t.Run("the removed member's undo", func(t *testing.T) {
		r := setUp(t)
		require.Equal(t, http.StatusNoContent, r.kim.do(t, http.MethodPost, occurrencePath(r.open, "complete"), "").Code)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.kim.do(t, http.MethodPost, occurrencePath(r.open, "undo"), "")
		})
		requireRefusal(t, rec, http.StatusUnauthorized, "not_signed_in")
		assert.Empty(t, r.ada.now(t).AnyTime, "the occurrence stays done")
		noRowNamesKim(t, r)
	})

	t.Run("the removed member's edit giving the task to themselves", func(t *testing.T) {
		r := setUp(t)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.kim.do(t, http.MethodPut, "/api/v1/tasks/"+r.task.ID, taskBody(t, "Bins", "scheduledDay", "2026-12-09", map[string]any{"assignee_id": r.kimID}))
		})
		requireRefusal(t, rec, http.StatusUnauthorized, "not_signed_in")
		noRowNamesKim(t, r)
	})

	t.Run("another member giving a task to the member being removed", func(t *testing.T) {
		r := setUp(t)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.ada.do(t, http.MethodPut, "/api/v1/tasks/"+r.task.ID, taskBody(t, "Bins", "noDate", "", map[string]any{"assignee_id": r.kimID}))
		})
		requireRefusal(t, rec, http.StatusUnprocessableEntity, "member_not_found")
		noRowNamesKim(t, r)
	})

	t.Run("another member creating a task for the member being removed", func(t *testing.T) {
		r := setUp(t)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.ada.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Kim's", "noDate", "", map[string]any{"assignee_id": r.kimID}))
		})
		requireRefusal(t, rec, http.StatusUnprocessableEntity, "member_not_found")
		noRowNamesKim(t, r)
	})

	t.Run("the removed member changing their language", func(t *testing.T) {
		r := setUp(t)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.kim.do(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`)
		})
		requireRefusal(t, rec, http.StatusUnauthorized, "not_signed_in")
	})

	t.Run("the removed member signing in", func(t *testing.T) {
		r := setUp(t)
		rec := r.s.removeDuring(t, r.household, r.kimID, func() *httptest.ResponseRecorder {
			return r.s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "kim@example.com", testPassword))
		})
		requireRefusal(t, rec, http.StatusUnauthorized, "invalid_credentials")
		assert.Nil(t, sessionCookie(rec))
		noRowNamesKim(t, r)
	})
}

// The real removal (DELETE /api/v1/members/{id}) takes its locks in the order
// every change to tasks follows. A transaction that holds what a task write
// holds first (the household's tasks lock, as create, edit and undo take
// it; or a task's row, as complete and discard take it) and then the
// member's row, as every task write naming the member does last, is waited
// for by the removal and never deadlocks with it.
func TestTheRemovalWaitsForATaskWriteInProgress(t *testing.T) {
	for name, hold := range map[string]string{
		"the tasks lock": `SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.tasks:' || $1::text, 0))`,
		"a task's row":   `SELECT id FROM tasks WHERE household_id = $1 AND assignee_id = $2 FOR UPDATE`,
	} {
		t.Run(name, func(t *testing.T) {
			s := newAppStack(t, appConfig(testHTTPConfig()))
			adaCookie := s.createHousehold(t, "ada@example.com", "en")
			ada := tasksAPI{s, adaCookie}
			kimCookie, kimMe := s.inviteMember(t, membersAPI{s, adaCookie}, "Kim", "kim@example.com")
			household, kimID := kimMe.Household.Id.String(), kimMe.Member.Id.String()
			tasksAPI{s, kimCookie}.create(t, taskBody(t, "Kim's", "noDate", "", map[string]any{"assignee_id": kimID}))

			ctx := t.Context()
			tx, err := s.admin.Begin(ctx)
			require.NoError(t, err)
			defer func() { _ = tx.Rollback(ctx) }()
			args := []any{household}
			if name == "a task's row" {
				args = append(args, kimID)
			}
			_, err = tx.Exec(ctx, hold, args...)
			require.NoError(t, err)

			answer := make(chan *httptest.ResponseRecorder, 1)
			go func() { answer <- ada.do(t, http.MethodDelete, "/api/v1/members/"+kimID, "") }()
			require.Eventually(t, func() bool {
				var waiting int
				err := s.admin.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity
					WHERE datname = current_database() AND wait_event_type = 'Lock' AND pid <> pg_backend_pid()`).Scan(&waiting)
				return err == nil && waiting > 0
			}, 5*time.Second, 5*time.Millisecond, "the removal waits")
			// The write in progress now holds the member's row: the removal
			// has not taken it yet.
			var held string
			require.NoError(t, tx.QueryRow(ctx, `SELECT id::text FROM members WHERE household_id = $1 AND id = $2 FOR KEY SHARE`, household, kimID).Scan(&held))
			assert.Equal(t, kimID, held)
			require.NoError(t, tx.Commit(ctx))
			select {
			case rec := <-answer:
				require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
			case <-time.After(10 * time.Second):
				t.Fatal("the removal did not finish after the write")
			}
			assert.Zero(t, s.rows(t, "sessions WHERE member_id = '"+kimID+"'"))
		})
	}
}

// The removal holds only the rows of the tasks given to the member: a task
// they merely completed is not waited for, so a long write to it does not
// hold the removal up.
func TestTheRemovalLeavesTheTasksTheMemberOnlyActedOn(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	adaCookie := s.createHousehold(t, "ada@example.com", "en")
	ada := tasksAPI{s, adaCookie}
	kimCookie, kimMe := s.inviteMember(t, membersAPI{s, adaCookie}, "Kim", "kim@example.com")
	kim := tasksAPI{s, kimCookie}
	task := ada.create(t, taskBody(t, "Bins", "noDate", "", nil))
	var open string
	for _, row := range ada.now(t).AnyTime {
		if row.TaskID == task.ID {
			open = row.OccurrenceID
		}
	}
	require.Equal(t, http.StatusNoContent, kim.do(t, http.MethodPost, occurrencePath(open, "complete"), "").Code)

	ctx := t.Context()
	tx, err := s.admin.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.Exec(ctx, `SELECT id FROM tasks WHERE id = $1 FOR UPDATE`, task.ID)
	require.NoError(t, err)

	rec := ada.do(t, http.MethodDelete, "/api/v1/members/"+kimMe.Member.Id.String(), "")
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	require.NoError(t, tx.Commit(ctx))
	var actedBy *string
	require.NoError(t, s.admin.QueryRow(ctx, `SELECT acted_by::text FROM occurrences WHERE id = $1`, open).Scan(&actedBy))
	assert.Nil(t, actedBy, "what Kim did stays recorded, naming nobody")
}
