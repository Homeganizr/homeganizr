---
title: Translations
tags:
  - architecture
---

# Translations

Status: English, French and Spanish catalogues are in use.

Part of [[architecture]]. See [[product#Languages]] for the language choices members see.

## Catalogues and language

Every piece of text a person reads is translated, in the app and from the server.

| Where | How |
|---|---|
| Frontend | i18next with react-i18next. One JSON catalogue per language in `web/src/locales/`, bundled with the app; keys are typed from the English catalogue. No literal text in components: the ESLint rule `i18next/no-literal-string` fails on literal text in JSX and in every JSX attribute except a list of attributes that never hold language (`className`, `variant`, `href`…). In plain TypeScript it catches only direct cases such as assigning a literal to `document.title`; a string kept in a variable and shown later is not seen, so text never lives outside the catalogue. Plurals use i18next's plural keys. |
| Dates and numbers in the browser | Weekday names, month names and numbers come from the browser's `Intl`. The arrangement of a date is set per language in `web/src/i18n/format.ts`, so that the app and the server write a date the same way: English is day-first without commas ("Saturday 12 December 2026"), French writes "1er" for the first of the month, Spanish has no comma after the weekday. No component formats a date or number by hand. |
| Backend | go-i18n (`github.com/nicksnyder/go-i18n`) with `golang.org/x/text/language`. One TOML catalogue per language in `backend/internal/i18n/locales/`, embedded in the binary and loaded once at startup; a catalogue that does not load stops the program. Message ids are constants in `backend/internal/i18n/messages.go`. |
| Which language | The member's saved preference; before sign-in, or if none, the request's `Accept-Language`; otherwise English. The language travels in the context. The app stores the device choice under `homeganizr.language` and sends it as `Accept-Language`. It starts with the browser's language list on a first visit. A query for server-made text has the language in its key; when the language changes, the entries whose key is marked `follows` are refetched (see [[frontend#Frontend data]]). `Accept-Language` is read entry by entry: an unreadable entry is skipped, and a header over 1024 bytes or 20 entries is not read further. |
| Mail | The line of a mail that shows its link is one catalogue message (`mail.link_line`), so each language places its own punctuation: French has a no-break space before the colon. A mail whose link has no such line is refused when it is rendered and is not sent, so a new mail with a link must build it with the `linkLine` helper in `backend/internal/service/`. Subject, label, link and link line are refused if they hold a control character, a Unicode line or paragraph separator, or a format character such as a direction mark or a zero-width space. |
| API errors | Carry a stable `code` for programs and a `message` translated for people. Log lines stay in English and never carry the translated text. |
| Times of day | A time travels as `HH:MM` on a 24-hour clock and is written for people in the member's [[product#Time format\|time format]]: `h12` ("8:00 AM") or `h24` ("20:00"). The choice is stored in `members.time_format`, a nullable column limited to those two values, written under the same row-level security and per-column grant as the member's language. The member's record carries `chosen_time_format`, absent until they choose, and `time_format`, the one in effect: the chosen one, or the language's (12-hour in English, 24-hour in French and Spanish; `service.EffectiveTimeFormat`). The server writes the time into the schedule sentence with `schedule.DescribeAt`; the browser writes the time on a row with one function in `web/src/i18n/format.ts`, the same way. `PATCH /api/v1/me` takes `language`, `time_format` or both (`AccountService.UpdatePreferences`). There is no way back from a chosen format to following the language (orchestrator's decision, 2026-12-07): choosing the other key does the same. |
| Schedule sentences | `schedule.Describe`, `DescribeAt` (the sentence with a time of day), `Note` and `LongDate` take the language. Each schedule pattern is a whole message, plural on the interval, so that "every month" and "every 3 months" can be two different sentences in a language ("Le 15 de chaque mois." and "Le 15 du mois, tous les 3 mois."). Weekdays have three forms in the catalogue: as in a date, repeating ("le lundi"), and plural ("lundis"). A schedule the engine refuses carries a stable reason and a translated message. |
| Fallback | A text missing in a language is shown in English. A text built from several messages, such as a schedule sentence with its "Until …" sentence, falls back as a whole: never half in each language. |
| MCP | Tool names and descriptions stay in English, since they are read by agents, and so do JSON-RPC protocol errors. Tool results follow the request language. The current [[mcp#Member access\|MCP transport]] cannot use a member's saved language. |
| Checks | Missing or unused text fails the catalogue checks and test suite. Frontend: `npm --prefix web run i18n:check`, also run by the web tests, fails on a key missing from a language (including the plural forms that language needs), a key that English lacks, a key no code uses, a key built at run time, a translation whose variables or tags differ from English, and a call that does not pass the variables or the count its text needs. A translation identical to the English is listed as a warning. Backend: tests in `backend/internal/i18n` fail on a missing id or plural form, an id English lacks, an id no code uses, and a translation using a placeholder its message does not offer; ids are Go constants, so none is built at run time. Both run under `mise run test` and in CI. |

The web font test in `web/src/i18n/fontCoverage.test.ts` reads the glyph maps of the bundled WOFF and WOFF2 files for Bungee and both Silkscreen weights. It checks literal text from all three catalogues and its uppercase forms, so browser font fallback cannot hide a missing glyph. See [[design-brief#Chosen direction: arcade]].

English is the source language. French and Spanish ship with it (owner's decision, 2026-12-05).

Translating is a role of its own (`translator`, see [[workflow#Agents]]): after each piece of work it lists the missing keys, looks at the screen each text appears on, and chooses the translation in that context. Developers add the English text and the key; they do not translate. When a developer renames a key or message id, the translated text moves with it; when the meaning changes, the old translation is removed so the check reports it. The terms chosen for each concept are in `web/src/locales/GLOSSARY.md`, for the app and the server.
