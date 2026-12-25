package service

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/picture"
)

const (
	// uploadsPerMember is how many pictures one member, agents included, may
	// have under way. A household has five members, so at most ten files of
	// picture.MaxBytes are held at once.
	uploadsPerMember = 2
	// uploadWait is how long one more waits for a place, its file unread. It is
	// well below the time a connection may stay silent (uploadStall in the api
	// package), so the file can still be read afterwards.
	uploadWait = 5 * time.Second
	// decodeWait is how long a file waits to be decoded: one is at a time,
	// because decoding is what takes memory (picture.MaxDecodeMemory).
	decodeWait = 60 * time.Second
)

// UploadGate bounds the memory that adding pictures takes: a few uploads for
// each member, and one decoder for all. How long a file may take to arrive is
// not its concern: the request has its own time limits.
type UploadGate struct {
	mu sync.Mutex
	// places has one channel for each member, which holds a value for each of
	// the member's uploads.
	places map[uuid.UUID]chan struct{}
	// decoder holds a value while a file is being decoded.
	decoder chan struct{}
	// process is picture.Process.
	process func(ctx context.Context, file []byte) (picture.Copies, error)
}

func NewUploadGate() *UploadGate {
	return &UploadGate{places: map[uuid.UUID]chan struct{}{}, decoder: make(chan struct{}, 1), process: picture.Process}
}

// enter takes one of the member's places, or returns ErrPicturesBusy when none
// comes free in time. The caller calls leave when the picture is stored or
// refused.
func (g *UploadGate) enter(ctx context.Context, member uuid.UUID) (leave func(), err error) {
	g.mu.Lock()
	places, ok := g.places[member]
	if !ok {
		places = make(chan struct{}, uploadsPerMember)
		g.places[member] = places
	}
	g.mu.Unlock()
	return take(ctx, places, uploadWait)
}

// decode makes the copies of the file when the decoder is free, or returns
// ErrPicturesBusy when that takes too long.
func (g *UploadGate) decode(ctx context.Context, file []byte) (picture.Copies, error) {
	done, err := take(ctx, g.decoder, decodeWait)
	if err != nil {
		return picture.Copies{}, err
	}
	defer done()
	return g.process(ctx, file)
}

// take puts a value in the channel, which has room for as many as may work at
// once, and returns what takes it out again.
func take(ctx context.Context, places chan struct{}, wait time.Duration) (free func(), err error) {
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case places <- struct{}{}:
		return func() { <-places }, nil
	case <-timer.C:
		return nil, ErrPicturesBusy
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// readPicture reads the file into memory, up to the most a picture may have.
func readPicture(from io.Reader) ([]byte, error) {
	file, err := io.ReadAll(io.LimitReader(from, picture.MaxBytes+1))
	var tooLarge *http.MaxBytesError
	switch {
	case errors.As(err, &tooLarge) || len(file) > picture.MaxBytes:
		return nil, ErrPictureTooLarge
	case err != nil:
		return nil, fmt.Errorf("%w: %w", ErrUploadInterrupted, err)
	}
	return file, nil
}
