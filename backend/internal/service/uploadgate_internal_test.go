package service

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"testing"
	"testing/iotest"
	"testing/synctest"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/picture"
)

func TestAMemberHasTwoUploadsAtOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g, member := NewUploadGate(), uuid.New()
		_, err := g.enter(t.Context(), member)
		require.NoError(t, err)
		leave, err := g.enter(t.Context(), member)
		require.NoError(t, err)

		start := time.Now()
		_, err = g.enter(t.Context(), member)
		require.ErrorIs(t, err, ErrPicturesBusy)
		assert.Equal(t, uploadWait, time.Since(start))

		start = time.Now()
		_, err = g.enter(t.Context(), uuid.New())
		require.NoError(t, err, "another member has places of their own")
		assert.Zero(t, time.Since(start))

		time.AfterFunc(time.Second, leave)
		_, err = g.enter(t.Context(), member)
		require.NoError(t, err, "a place came free while it waited")
		assert.Equal(t, time.Second, time.Since(start))
	})
}

func TestOneFileIsDecodedAtATime(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		decoding, decoded := 0, 0
		g.process = func(context.Context, []byte) (picture.Copies, error) {
			decoding++
			assert.Equal(t, 1, decoding)
			time.Sleep(time.Second)
			decoding--
			decoded++
			return picture.Copies{}, nil
		}
		for range 10 {
			go func() {
				_, err := g.decode(t.Context(), nil)
				assert.NoError(t, err)
			}()
		}
		time.Sleep(time.Minute)
		synctest.Wait()
		assert.Equal(t, 10, decoded)
	})
}

func TestAFileDoesNotWaitForTheDecoderForEver(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		stuck := make(chan struct{})
		g.process = func(context.Context, []byte) (picture.Copies, error) {
			<-stuck
			return picture.Copies{}, picture.ErrUnreadable
		}
		go func() { _, _ = g.decode(t.Context(), nil) }()
		synctest.Wait()

		start := time.Now()
		_, err := g.decode(t.Context(), nil)
		require.ErrorIs(t, err, ErrPicturesBusy)
		assert.Equal(t, decodeWait, time.Since(start))
		ctx, cancel := context.WithTimeout(t.Context(), time.Second)
		defer cancel()
		_, err = g.decode(ctx, nil)
		require.ErrorIs(t, err, context.DeadlineExceeded)

		close(stuck)
		_, err = g.decode(t.Context(), nil)
		assert.ErrorIs(t, err, picture.ErrUnreadable, "the decoder is free again")
	})
}

func TestReadPicture(t *testing.T) {
	largest := make([]byte, picture.MaxBytes)
	file, err := readPicture(bytes.NewReader(largest))
	require.NoError(t, err)
	assert.Len(t, file, picture.MaxBytes)
	_, err = readPicture(bytes.NewReader(append(largest, 0)))
	require.ErrorIs(t, err, ErrPictureTooLarge)
	_, err = readPicture(iotest.ErrReader(&http.MaxBytesError{Limit: 1}))
	require.ErrorIs(t, err, ErrPictureTooLarge)
	cut := errors.New("cut")
	_, err = readPicture(iotest.ErrReader(cut))
	require.ErrorIs(t, err, ErrUploadInterrupted)
	require.ErrorIs(t, err, cut)
}
