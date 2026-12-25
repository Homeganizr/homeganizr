// Package broken holds calls the placeholder check must refuse.
package broken

import (
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

type held struct{ id i18n.MessageID }

func helper(id i18n.MessageID) string { return i18n.Render(language.English, id, nil) }

func data() i18n.Data { return i18n.Data{} }

type shower interface {
	show(id i18n.MessageID) string
}

type plain struct{}

func (plain) show(id i18n.MessageID) string { return i18n.Render(language.English, id, nil) }

type box[T any] struct{}

func (box[T]) print(id i18n.MessageID) string { return i18n.Render(language.English, id, nil) }

func generic[T any](_ T, id i18n.MessageID) string { return i18n.Render(language.English, id, nil) }

var table = map[string]i18n.MessageID{"a": i18n.ScheduleShorterMonths}

// Indirect calls renderers that are not plain functions.
func Indirect(s shower) []string {
	return []string{
		s.show(i18n.ErrorTooManyPictures),
		box[int]{}.print(i18n.ScheduleOnceOnAt),
		generic[int](1, i18n.ScheduleOnceByAt),
	}
}

// Unfollowed does what the check does not follow.
func Unfollowed(n int) string {
	data := i18n.Data{"Date": "today"}
	delete(data, "Date")
	for range n {
		if n > 1 {
			break
		}
		if n > 2 {
			continue
		}
		data["Date"] = "today"
	}
	switch n {
	case 0:
		fallthrough
	case 1:
		table["b"] = i18n.ScheduleUntil
	}
	return i18n.Render(language.English, i18n.ScheduleUntil, data)
}

// Calls makes every kind of broken call once.
func Calls(name string, ok bool) []any {
	var d i18n.Data
	if ok {
		d = i18n.Data{"Date": "today"}
	}
	render := i18n.Render
	return []any{
		i18n.Render(language.English, i18n.MailLinkLine, i18n.Data{"Text": "a"}),
		i18n.Render(language.English, i18n.MailLinkLine, i18n.Data{"Text": "a", "Lnik": "b"}),
		i18n.Render(language.English, i18n.ScheduleUntil, nil),
		i18n.Render(language.English, i18n.MailInviteBody, i18n.Data{"Inviter": "a"}),
		i18n.Render(language.English, i18n.MessageID(name), nil),
		i18n.Render(language.English, i18n.ScheduleUntil, data()),
		render,
		helper(i18n.ScheduleAt),
		held{id: i18n.ScheduleOnceOn},
		i18n.Render(language.English, i18n.ScheduleOnceBy, d),
	}
}
