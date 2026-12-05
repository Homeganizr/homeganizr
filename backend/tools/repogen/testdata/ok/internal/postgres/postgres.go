package postgres

import "context"

type WidgetRepository struct{}

type NoteRepository struct{}

func (*NoteRepository) Ping(ctx context.Context) error { return nil }

func (*WidgetRepository) Ping(ctx context.Context) error { return nil }

// helper is unexported and therefore not checked against the interface.
func (*WidgetRepository) helper() {}
