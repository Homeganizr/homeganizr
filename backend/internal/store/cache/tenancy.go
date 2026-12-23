package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The household and identity repositories are not cached: every method is a
// generated pass-through. Household reads happen inside a transaction whose
// writes a cache could not see, and the identity tables decide who is
// signed in, where a stale answer is a security fault.

// HouseholdRepository wraps a store.HouseholdRepository.
type HouseholdRepository struct {
	next store.HouseholdRepository
}

func NewHouseholdRepository(next store.HouseholdRepository) *HouseholdRepository {
	return &HouseholdRepository{next: next}
}

// RollForwardRepository wraps a store.RollForwardRepository.
type RollForwardRepository struct {
	next store.RollForwardRepository
}

func NewRollForwardRepository(next store.RollForwardRepository) *RollForwardRepository {
	return &RollForwardRepository{next: next}
}

// MemberRepository wraps a store.MemberRepository.
type MemberRepository struct {
	next store.MemberRepository
}

func NewMemberRepository(next store.MemberRepository) *MemberRepository {
	return &MemberRepository{next: next}
}

// PlaceRepository wraps a store.PlaceRepository.
type PlaceRepository struct {
	next store.PlaceRepository
}

func NewPlaceRepository(next store.PlaceRepository) *PlaceRepository {
	return &PlaceRepository{next: next}
}

// ItemRepository wraps a store.ItemRepository.
type ItemRepository struct {
	next store.ItemRepository
}

func NewItemRepository(next store.ItemRepository) *ItemRepository {
	return &ItemRepository{next: next}
}

// PictureRepository wraps a store.PictureRepository.
type PictureRepository struct {
	next store.PictureRepository
}

func NewPictureRepository(next store.PictureRepository) *PictureRepository {
	return &PictureRepository{next: next}
}

// PictureErasureRepository wraps a store.PictureErasureRepository.
type PictureErasureRepository struct {
	next store.PictureErasureRepository
}

func NewPictureErasureRepository(next store.PictureErasureRepository) *PictureErasureRepository {
	return &PictureErasureRepository{next: next}
}

// TaskRepository wraps a store.TaskRepository.
type TaskRepository struct {
	next store.TaskRepository
}

func NewTaskRepository(next store.TaskRepository) *TaskRepository {
	return &TaskRepository{next: next}
}

// OccurrenceRepository wraps a store.OccurrenceRepository.
type OccurrenceRepository struct {
	next store.OccurrenceRepository
}

func NewOccurrenceRepository(next store.OccurrenceRepository) *OccurrenceRepository {
	return &OccurrenceRepository{next: next}
}

// CredentialRepository wraps a store.CredentialRepository.
type CredentialRepository struct {
	next store.CredentialRepository
}

func NewCredentialRepository(next store.CredentialRepository) *CredentialRepository {
	return &CredentialRepository{next: next}
}

// SessionRepository wraps a store.SessionRepository.
type SessionRepository struct {
	next store.SessionRepository
}

func NewSessionRepository(next store.SessionRepository) *SessionRepository {
	return &SessionRepository{next: next}
}

// ThrottleRepository wraps a store.ThrottleRepository.
type ThrottleRepository struct {
	next store.ThrottleRepository
}

func NewThrottleRepository(next store.ThrottleRepository) *ThrottleRepository {
	return &ThrottleRepository{next: next}
}

// RateLimitRepository wraps a store.RateLimitRepository.
type RateLimitRepository struct {
	next store.RateLimitRepository
}

func NewRateLimitRepository(next store.RateLimitRepository) *RateLimitRepository {
	return &RateLimitRepository{next: next}
}

// PendingConfirmationRepository wraps a store.PendingConfirmationRepository.
type PendingConfirmationRepository struct {
	next store.PendingConfirmationRepository
}

func NewPendingConfirmationRepository(next store.PendingConfirmationRepository) *PendingConfirmationRepository {
	return &PendingConfirmationRepository{next: next}
}

// PasswordResetRepository wraps a store.PasswordResetRepository.
type PasswordResetRepository struct {
	next store.PasswordResetRepository
}

func NewPasswordResetRepository(next store.PasswordResetRepository) *PasswordResetRepository {
	return &PasswordResetRepository{next: next}
}

// DeviceRepository wraps a store.DeviceRepository. Not cached: a removed or
// replaced marker must stop working at once, on every instance.
type DeviceRepository struct {
	next store.DeviceRepository
}

func NewDeviceRepository(next store.DeviceRepository) *DeviceRepository {
	return &DeviceRepository{next: next}
}
