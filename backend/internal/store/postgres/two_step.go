package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// TwoStepRepository stores the two-step sign-in of the members.
type TwoStepRepository struct{}

func NewTwoStepRepository() *TwoStepRepository { return &TwoStepRepository{} }

func (r *TwoStepRepository) PutSetup(ctx context.Context, memberID uuid.UUID, secret []byte, at, expires time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.PutTwoStepSetup(ctx, gen.PutTwoStepSetupParams{MemberID: memberID, Secret: secret, CreatedAt: at, ExpiresAt: expires}))
}

func (r *TwoStepRepository) Get(ctx context.Context, memberID uuid.UUID) (store.TwoStep, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.TwoStep{}, err
	}
	row, err := q.GetTwoStep(ctx, memberID)
	return store.TwoStep{
		MemberID: row.MemberID, Secret: row.Secret, ExpiresAt: row.ExpiresAt, ConfirmedAt: row.ConfirmedAt, LastStep: row.LastStep,
		WrongCodes: int(row.WrongCodes), CodesWaitUntil: row.CodesWaitUntil,
	}, notFound(err)
}

func (r *TwoStepRepository) Confirm(ctx context.Context, memberID uuid.UUID, step int64, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.ConfirmTwoStep(ctx, gen.ConfirmTwoStepParams{MemberID: memberID, Step: step, At: at}))
}

func (r *TwoStepRepository) UseCode(ctx context.Context, memberID uuid.UUID, step int64) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.UseTwoStepCode(ctx, gen.UseTwoStepCodeParams{MemberID: memberID, Step: step}))
}

func (r *TwoStepRepository) SaveWrongCodes(ctx context.Context, memberID uuid.UUID, wrong int, until *time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.SaveWrongCodes(ctx, gen.SaveWrongCodesParams{MemberID: memberID, WrongCodes: clampInt32(wrong), CodesWaitUntil: until}))
}

func (r *TwoStepRepository) Delete(ctx context.Context, memberID uuid.UUID) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.DeleteTwoStep(ctx, memberID)
	return n > 0, err
}

func (r *TwoStepRepository) DropWaiting(ctx context.Context, memberID uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if err := q.DeleteTwoStepSetup(ctx, memberID); err != nil {
		return err
	}
	return q.DeleteSecondStepsOfMember(ctx, memberID)
}

func (r *TwoStepRepository) ListOn(ctx context.Context) ([]uuid.UUID, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	return q.ListTwoStepMembers(ctx)
}

func (r *TwoStepRepository) ReplaceRecoveryCodes(ctx context.Context, memberID uuid.UUID, hashes [][]byte) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if err := q.DeleteRecoveryCodes(ctx, memberID); err != nil {
		return err
	}
	return q.AddRecoveryCodes(ctx, gen.AddRecoveryCodesParams{MemberID: memberID, CodeHashes: hashes})
}

func (r *TwoStepRepository) UseRecoveryCode(ctx context.Context, memberID uuid.UUID, hash []byte) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.UseRecoveryCode(ctx, gen.UseRecoveryCodeParams{MemberID: memberID, CodeHash: hash})
	return n > 0, err
}

func (r *TwoStepRepository) CountRecoveryCodes(ctx context.Context, memberID uuid.UUID) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountRecoveryCodes(ctx, memberID)
	return int(n), err
}

func (r *TwoStepRepository) CreateSecondStep(ctx context.Context, s store.NewSecondStep) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if err := q.DeleteExpiredSecondStepsOfMember(ctx, gen.DeleteExpiredSecondStepsOfMemberParams{MemberID: s.MemberID, Now: s.At}); err != nil {
		return err
	}
	return q.CreateSecondStep(ctx, gen.CreateSecondStepParams{
		ProofHash: s.ProofHash, CookieHash: s.CookieHash, MemberID: s.MemberID, DeviceID: s.DeviceID, CreatedAt: s.At, ExpiresAt: s.ExpiresAt,
	})
}

func (r *TwoStepRepository) GetSecondStep(ctx context.Context, proofHash, cookieHash []byte) (store.SecondStep, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.SecondStep{}, err
	}
	row, err := q.GetSecondStep(ctx, gen.GetSecondStepParams{ProofHash: proofHash, CookieHash: cookieHash})
	return store.SecondStep{MemberID: row.MemberID, DeviceID: row.DeviceID, Failures: int(row.Failures), ExpiresAt: row.ExpiresAt}, notFound(err)
}

func (r *TwoStepRepository) FailSecondStep(ctx context.Context, proofHash []byte) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.FailSecondStep(ctx, proofHash)
	return int(n), notFound(err)
}

func (r *TwoStepRepository) DeleteSecondStep(ctx context.Context, proofHash []byte) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.DeleteSecondStep(ctx, proofHash))
}

func (r *TwoStepRepository) DeleteExpiredSetups(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredTwoStepSetups(ctx, gen.DeleteExpiredTwoStepSetupsParams{Now: &now, Most: clampInt32(limit)})
}

func (r *TwoStepRepository) DeleteExpiredSecondSteps(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredSecondSteps(ctx, gen.DeleteExpiredSecondStepsParams{Now: now, Most: clampInt32(limit)})
}
