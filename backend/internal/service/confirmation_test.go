package service

import (
	"context"
	"testing"
	"testing/synctest"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

type confirmationLookupFunc func(context.Context, func(context.Context) error) error

func (f confirmationLookupFunc) Do(ctx context.Context, lookup func(context.Context) error) error {
	return f(ctx, lookup)
}

type unregisteredRecipient struct{ store.CredentialRepository }

func (unregisteredRecipient) FindByEmail(context.Context, string) (store.Credential, error) {
	return store.Credential{}, store.ErrNotFound
}

type confirmationSendFunc func(context.Context, mail.Message) error

func (f confirmationSendFunc) Send(ctx context.Context, message mail.Message) error {
	return f(ctx, message)
}

func TestConfirmationDeliveryHasSeparateLookupAndSMTPBudgets(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		root, stop := context.WithCancel(t.Context())
		defer stop()

		var lookupDone <-chan struct{}
		accounts := NewAccountService(AccountDeps{
			Credentials: unregisteredRecipient{},
			IdentityTx: confirmationLookupFunc(func(ctx context.Context, lookup func(context.Context) error) error {
				lookupDone = ctx.Done()
				deadline, ok := ctx.Deadline()
				require.True(t, ok)
				require.Equal(t, 30*time.Second, time.Until(deadline))
				time.Sleep(25 * time.Second)
				return lookup(ctx)
			}),
		}, AccountConfig{})
		sent := false
		sender := confirmationSendFunc(func(ctx context.Context, _ mail.Message) error {
			sent = true
			select {
			case <-lookupDone:
			default:
				t.Fatal("the lookup context is still live during delivery")
			}
			// The relay can spend longer than the former job-wide deadline.
			delivery, cancel := context.WithTimeout(ctx, 45*time.Second)
			defer cancel()
			deadline, ok := delivery.Deadline()
			require.True(t, ok)
			require.Equal(t, 45*time.Second, time.Until(deadline))
			time.Sleep(35 * time.Second)
			require.NoError(t, delivery.Err())
			stop()
			require.ErrorIs(t, delivery.Err(), context.Canceled)
			return delivery.Err()
		})
		confirmations := NewConfirmations(root, accounts, sender, "https://example.test")
		confirmations.deliver(root, confirmationDelivery{email: "recipient@example.test", language: "en"})
		require.True(t, sent)
	})
}
