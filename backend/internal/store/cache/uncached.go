package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// These repositories are not cached: every method is a generated
// pass-through. They read inside a transaction whose writes a cache could not
// see, and some decide who is signed in, where a stale answer is a security
// fault.

// HouseholdRepository wraps a store.HouseholdRepository.
type HouseholdRepository struct {
	next store.HouseholdRepository
}

func NewHouseholdRepository(next store.HouseholdRepository) *HouseholdRepository {
	return &HouseholdRepository{next: next}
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

// PasswordResetRepository wraps a store.PasswordResetRepository.
type PasswordResetRepository struct {
	next store.PasswordResetRepository
}

func NewPasswordResetRepository(next store.PasswordResetRepository) *PasswordResetRepository {
	return &PasswordResetRepository{next: next}
}

// DeviceRepository wraps a store.DeviceRepository.
type DeviceRepository struct {
	next store.DeviceRepository
}

func NewDeviceRepository(next store.DeviceRepository) *DeviceRepository {
	return &DeviceRepository{next: next}
}

// InviteRepository wraps a store.InviteRepository.
type InviteRepository struct {
	next store.InviteRepository
}

func NewInviteRepository(next store.InviteRepository) *InviteRepository {
	return &InviteRepository{next: next}
}

// AgentTokenRepository wraps a store.AgentTokenRepository.
type AgentTokenRepository struct {
	next store.AgentTokenRepository
}

func NewAgentTokenRepository(next store.AgentTokenRepository) *AgentTokenRepository {
	return &AgentTokenRepository{next: next}
}

// EmailChangeRepository wraps a store.EmailChangeRepository.
type EmailChangeRepository struct {
	next store.EmailChangeRepository
}

func NewEmailChangeRepository(next store.EmailChangeRepository) *EmailChangeRepository {
	return &EmailChangeRepository{next: next}
}

// DemoRepository wraps a store.DemoRepository.
type DemoRepository struct {
	next store.DemoRepository
}

func NewDemoRepository(next store.DemoRepository) *DemoRepository {
	return &DemoRepository{next: next}
}

// TwoStepRepository wraps a store.TwoStepRepository.
type TwoStepRepository struct {
	next store.TwoStepRepository
}

func NewTwoStepRepository(next store.TwoStepRepository) *TwoStepRepository {
	return &TwoStepRepository{next: next}
}

// AgentConnectionRepository wraps a store.AgentConnectionRepository.
type AgentConnectionRepository struct {
	next store.AgentConnectionRepository
}

func NewAgentConnectionRepository(next store.AgentConnectionRepository) *AgentConnectionRepository {
	return &AgentConnectionRepository{next: next}
}
