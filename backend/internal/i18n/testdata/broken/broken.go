// Package broken holds calls the placeholder check must refuse.
package broken

import (
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

type held struct{ id i18n.MessageID }

func helper(id i18n.MessageID) string { return i18n.Render(language.English, id, nil) }

func data() i18n.Data { return i18n.Data{} }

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
