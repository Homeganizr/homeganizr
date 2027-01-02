# Homeganizr — design brief

Status: Arcade is the chosen direction. The mockups cover the main screens and the component sheet. The differences below identify where the mockups and shipped app diverge.

## Direction

Retro neon.

- **Dark** surfaces with **very bright neon** accent colours.
- **Squared** shapes. Corners may be very slightly rounded, never pill-shaped.
- **Clicky controls.** A button looks raised off the page by default. Pressing it pushes it flush with the page; releasing it pops it back out. The same physical feel applies to checkboxes, toggles and other pressable things.

## Chosen direction: arcade

80s arcade cabinet and synthwave. The source of truth for values is the token block at the top of `design/mockups/arcade/styles.css`.

| Aspect | Rule |
|---|---|
| Surfaces | Near-black indigo, from `#07061a` (wells) through `#0d0b26` (page) to `#1f1b52` (raised faces). |
| Magenta `#ff2e9a` | The main action. |
| Cyan `#22e5ff` | State: selected, done, current. |
| Yellow `#ffe345` | Focus ring and small labels; used sparingly. |
| Member markers | Magenta, yellow, lime `#b6ff3b`, violet `#b99bff`, sky `#8fb4ff`. Cyan is never a person's colour, since it means state. |
| Navigation | Computer: a left rail with Now, Upcoming, All tasks, House, and "Add task" in the page header. Phone, and every window narrower than 1000px: a bottom bar with Now, Upcoming, All tasks and Things, sharing the width; House sits in the top bar. The bar has no Add key (owner's decision, 2026-12-25): a bare "Add" no longer says what it adds, since places and items can be added too. Now, Upcoming and All tasks show the computer's "Add task" key under the header text, with its full label, which fits at 320px in French and Spanish; Things keeps its own keys for adding a place or an item. "Things" ([[places]]) comes after All tasks (rail: Now, Upcoming, All tasks, Things, House). Below 375px wide the bar's labels are 9px instead of 10px. The mockups still show the bar with its Add key and no "Add task" key in the phone header; the build is the reference. |
| Undo | A completed or discarded row stays in place with an Undo key and a bar that runs down over 6 seconds, then folds away. |
| Time of day | A small flat plate in the pixel font, yellow on a sunk well, on its own line above the title of a task that has a [[product#Time of day\|time]]; on All tasks it follows the next date. One look for every time, whether it has passed or not. A task without a time has no plate and no empty place for one. |
| Red | Not in the palette. |
| Depth | Hard offset slabs with zero blur (3, 4 and 8px). Soft glow only on lit states. |
| Radii | 2 and 4px. |
| Type | Bungee for headings and button labels, Silkscreen for small labels, Atkinson Hyperlegible for body text. |

## The two directions not chosen: terminal and signage

Three looks were mocked up from the same brief (retro neon, squared, clicky) so the owner could compare them side by side. Arcade was chosen. The other two stay in the repository as a record of what was considered:

| Direction | What it is | State |
|---|---|---|
| `terminal` | An old computer screen and keyboard: warm black, phosphor green and amber text, monospace type, buttons shaped like keycaps. | Now screen, task editor and component sheet only. Frozen as first drawn. |
| `signage` | A neon tube sign: blue-black surfaces, pink and mint glowing outlines, a script display font. | Now screen, task editor and component sheet only. Frozen as first drawn. |

Rules for both:

- Use `design/mockups/arcade/` for screen design. The join screen is `join.html`.
- They were drawn before several product decisions and are not kept in step with the [[product|product specification]]. Do not read behaviour from them.
- They are not the colour variants described below. A variant keeps arcade's shapes, depth and type and changes only colours; these two differ in all of those.
- They are not updated or reviewed again. Removing them is the owner's call.

## Colour variants (later)

The owner wants to offer a few colour variants eventually: same shapes, depth and type, different colours. The implementation must therefore use semantic colour roles in every widget, so a variant is only a new set of palette values. (The mockups keep their CSS variables; the app's roles carry the same names.) See [[frontend#Theming]]. The mockups do not need to change for this.

## The app icon

The icon (owner's choice, 2026-12-25) is the striped sunset sun of the sign-in screen, yellow `#ffe345` to magenta `#ff2e9a`, with a dark house in front that has a chimney and a door, on a sky from `#140f3d` to `#4a1670`. It has no text.

- **iPhone and iPad:** the icon, a dark look (the sun and house on the system's dark background) and a tinted look (grey, coloured by the system). The three were looked at on a simulator's home screen.
- **Android:** an adaptive icon, with the sun inside the safe zone on the sky's colours, and a one-colour layer for themed icons. It was checked as images under a circle and a rounded square, not on a device.
- **Browser:** the favicon is a simpler drawing on a 16-pixel grid, with two stripes, because the full icon blurs at that size. The web manifest has the full icon, plain and maskable.
- **Launch screens** show the sun alone on the page colour.
- **An alternative** is kept in `assets/` and used nowhere: a magenta arcade key with the same kind of house. The owner wanted it kept; there is no way to choose it in the app.

How the files are made is in [[frontend#Icons]].

## Constraints

- Phone and computer layouts carry equal weight; every screen is designed at both sizes.
- No blame styling: a task past its date gets no red alarm, warning icon or counter. The same holds for a task past its [[product#Time of day|time of day]]: its row and its time plate never change with the clock. See [[product#Principles]], principle 1.
- Text must stay readable: neon is for accents, borders and glow, body text keeps strong contrast on the dark surface.
- Motion respects the "reduce motion" system setting: animations are removed, but a pressed control still shows its pressed position instantly, because the press is feedback. The undo bar's countdown is hidden.
- Every control is usable by keyboard and has a visible focus state. A control that is busy (its request is on its way) keeps focus and shows it is busy, and does nothing until the answer arrives.
- Keyboard order follows what is seen: a skip link to the content first, then the top of the screen, the content, and on phone the bottom bar last.
- Changing screen sets the page title and moves focus to the screen's heading.
- The large display heading is for the main screens; inner screens such as the task editor use the plain heading.

## Mockups

Static HTML mockups live in `design/mockups/<direction>/`; `design/mockups/README.md` says which folder is which. Each direction is self-contained (no build step, no external dependency besides web fonts) and covers at least the Now screen, the task editor and a component sheet. The arcade mockups also cover sign-in, the household's setup, Upcoming, All tasks and House. Open `index.html` in each folder. The repository holds no screenshots of the mockups (owner's decision, 2026-12-25): open the page at 375px and 1280px wide.

| Direction | Idea | Fonts |
|---|---|---|
| `arcade` | Synthwave: indigo surfaces, magenta and cyan, hard block shadows | Bungee, Silkscreen, Atkinson Hyperlegible |
| `terminal` | CRT and keycaps: warm black, phosphor green and amber, monospace | IBM Plex Mono, Doto |
| `signage` | Neon tube sign: blue-black, pink and mint glowing outlines | Yellowtail, Tilt Neon, Atkinson Hyperlegible |

The arcade folder holds: `signin.html` (on a phone its stage shows a half-set sun behind the logo above the horizon. The full form and Sign in key fit at 375×812. With the wrong-password note at 360×640, the key extends below the fold), `create.html` (set the household up; on a phone its stage is reduced to the logo so the whole form, down to its button, fits one 375x812 screen in English; the mockups are not translated), `join.html` (the join screen of an invite, in the compact layout with a logo-only stage on phones; `?state=unusable` for a link that can't be used), `now.html`, `upcoming.html`, `tasks.html`, `editor.html` (`?new=1` for a new task, `?time=on` with the "At a set time" switch on), `house.html`, `components.html`, and the shared `styles.css` and `app.js`. In the mockups, "today" is Wednesday 2 December 2026.


### Mockups of places and items

Six pages show the feature of [[places]]. It is built. `index.html` links to each page and state.

| Page | Shows | States |
|---|---|---|
| `things.html` | The Things screen, which is Home: the tree, Find, the keys to the two lists, Home's items and picture | `?q=shelf` (results), `?q=piano` (no result), `?empty=1` |
| `place.html?p=shelf` | A place: its items, the places inside, rename, move, delete | `?p=attic&empty=1`, `?p=tin` (the depth limit), `?p=cupboard&show=delete`, `?p=pantry&show=delete` (refused) |
| `item.html?i=drill` | Edit, move and delete an item | `?new=1&p=shelf`, `?i=flour` |
| `choose.html` | Choosing a place, one level at a time | |
| `lists.html` | "Expiring soon" | `?tab=low` ("Running low"), `?empty=1` |
| `label.html?p=shelf` | The label to print, with a drawn stand-in for the QR code | |

Not drawn: dragging (the handles work with the arrow keys), loading, busy and failed-save states, the place choice inside the task editor (it uses `choose.html`), and a real QR code.

### Two-step sign-in

Not drawn in the mockups. The QR code is dark on a light ground in every theme, with its quiet zone, at most 240 wide, so a phone's camera reads it on the dark arcade screen. The key is shown in groups of four characters. The recovery codes appear once in one box, side by side where there is room, with a single "Copy" key that copies them one per line. See [[product#Two-step sign-in]].

### Mockup verification

The scripted checks used headless Chrome. Safari, Firefox, physical phones and screen readers are outside that coverage.

### Where the app and mockups differ
- The built sign-in screen uses a shorter sunset band on phone viewports up to 680px tall. The logo, sun, horizon and grid stay visible, and the full wrong-password note and Sign in key fit at 360×640 in all three languages. The built short-phone stage is the reference when the mockup is updated. See [[product#Joining and signing in]].
- Upcoming is built from [[product#Upcoming]] and differs from its mockup on purpose; the build is the reference. The mockup covers one named month with a "Show the rest of December" key; the build covers a rolling five weeks with no such key (owner's decision, 2026-12-07), so the small calendar shows whole weeks, Monday to Sunday, from this week to the last one covered, under a range label ("7 Dec to 17 Jan") in place of a month title, with a small month label on the first of a month and the days outside the five weeks dim and inert. Its raised days are buttons, since they move the list and do not navigate. The mockup puts a checkbox on every row; in the build only a task's nearest occurrence has the checkbox and Discard (which the mockup lacks), and a later date of the same task is a plain row, its title aligned with the others by an empty space where the checkbox would be, with nothing that looks switched off. A date heading is announced with its date, so two "Saturday" headings can be told apart. The line under the page title has no link to Now. The [[product#Filters|filters]] sit above the small calendar as on the mockup; the words for a filter that matches nothing say "the next five weeks" where the mockup names the month.
- All tasks is built from [[product#All tasks]] and `tasks.html`; the build is the reference where they differ. It has no eyebrow line above the title. Its panel holds Find, Who and Room as on the mockup ([[product#Filters]]); "No tasks match" stays one state for the whole screen, where the mockup puts it inside the running section. A row gives the schedule in the words of Now ("One-off", "Every 2 weeks"), where the mockup writes a sentence ("Once, on Sun 29 Nov 2026"). The word "Next" is a pixel label on each row on a phone; on a computer the column heading says it and the row keeps it for screen readers only. The search icon sits beside the field. When a search leaves a section with nothing, the section is hidden.
- The editor's "Pause or delete" panel follows [[product#Done before|Done before]]. Its hint explains that pausing takes the task off Now and Upcoming. A one-off task offers deletion only. The delete dialog uses the shorter wording of [[product#Deleting]] for a one-off task or one that is already paused. A refused pause or resume shows the server's note at the switch in the editor's existing note style.
- The House mockup (`house.html`) was brought up to date on 2026-12-11 (owner's decision) and shows the screen as the owner and, with `?as=member`, as an ordinary member; a small "Mockup: view as" switch at its top exists in the mockup only. It carries the "Owner" tag, the "Household" panel and the seven sections in one column, the last being "Devices" with its remove dialog and, under the list, the quiet "Sign out everywhere else" key with its own dialog ([[product#Devices]]); its add-a-member and new-token forms end with the "Your password" field and its line (the mockup does not draw that field's notes: the build is the reference for them) ([[product#The household]]). The "Owner" tag is magenta through the `--tag-role` token: a role, where cyan ("Invited") is a state and dim ("You") is the reader. Where the two still differ the build is the reference: the mockup has no loading, busy, "Try again" or refused-save states, no "token shown once" block, its room handle does not drag, and its tool list is written by hand where the app gets each tool's group from the server. In the build the dialog's "Change time zone" key is the primary key and "Keep Paris" has the focus; after a refused save the dialog closes and the note shows in the panel; a saved zone is announced ("Time zone changed to Tokyo."). The picker has a search field; Escape first clears it, then closes the open picker and gives the focus back to "Change". A long zone name is cut off in the picker as on the setup screen.
- The Members panel is built from [[product#Members and invites]], and the mockup now follows it. Members show no email and no "Edit" key. The owner alone sees a "Remove" key on every row but their own (with a confirmation dialog), the waiting invites and the "Add a member" form. The form has no colour picker: a colour is given when the person joins, so a waiting invite's marker is a dashed outline with the initial. Invites go by email, so "Copy invite link" is replaced by "Send again", and "Cancel invite" reads "Withdraw"; under the name come the email and "Link good until" a date, or "The link has run out." The "Invited" tag is cyan, since it is a state; the mockup draws it, and "Signed in" in the Devices panel, with the same cyan state tag. The mockup does not draw the line a waiting invite's row shows when a "Send again" email could not be sent ("The email could not be sent. You can try again."); the build is the reference for it.
- The House mockup and the app agree since the tree of places was built: no "Rooms" panel, a "Things" tool group, and the fifth menu entry on every page. The component sheet shows place rows beside member rows. Where the Things screens differ from their mockups, the build is the reference: on a touch screen a picture is added with two keys, one for the camera and one for a file, and a new item can hold a picture before its first save; a task row shows a place by its own name; the task editor's field is "Place" with "No place"; the label is one size, 62 mm wide; and the place choice keeps its search and path in view on a phone.
- The language choice is mocked on the setup screen (`create.html`) (a "Language: English" line with a "Change" key that reveals three keys: English, Français, Español). The sign-in screen has none. The House screen's "Language" section uses the same three-key control.
- On the House screen the sections come in this order: Members, Household, Language, Time format, Agents, Devices, then the signed-in line (owner's decisions, 2026-12-06, 2026-12-07 and 2026-12-11), in one column at every size, in the build and in the mockup.
- The "Agents" panel on House ([[product#Agent access]]) is in the House mockup since 2026-12-11; the household's limits described here now sit in the "Household" panel ([[product#The household]]), and "Agents" keeps the member's tokens and "New token". It is made of what the other House panels already use: the rows, tags, notes and confirmation dialog of Members, the switches of the task editor, and the pressed keys of Time format. The owner has a switch for agent access and, behind a "Choose tools" key, one switch per tool under four headings (Reading, Tasks, Things, You); the other members read the same facts in words, with an "Allowed" or "Switched off" tag per tool and no switch. A token just created is shown once in a lit frame, in place of the form, with "Copy", the address and "Done". When agent access is off, the per-tool switches are dimmed but keep their state. Past 10 active tokens the form stays and shows the server's plain note. The only new styles are layout.
- The time of day ([[product#Time of day]]) is in the mockups: the plate on the rows of Now, Upcoming and All tasks; in the editor's "When" panel a switch, "At a set time", that reveals a time field, built like "Ends on a date" and absent for a one-off task with no date (choosing "No date" clears the time at once); and on House a "Time format" panel with two keys, "12-hour" and "24-hour", each showing an example. The mockups write times the 12-hour way; the static component sheet and the app's House screen show both. The plate stays in both Undo rows (orchestrator's decision, 2026-12-07: a row changes as little as possible). Still to check outside headless Chrome: the browser's own time picker in Safari, Firefox and on a phone.
- The [[product#Forgotten password|forgotten-password]] screens have no mockup of their own. Both use the compact layout of the join screen (`join.html`), and the build is the reference. The sign-in mockup (`signin.html`) lacks the "Forgot your password?" line that the build has under the form; on a small phone in Spanish, with a wrong-password note showing, that line can fall just below the first screen. On "Check your inbox" the one raised key is "Send it again" and "Back to sign in" is a text link.
- Places can be reordered on the Things screen and on a place's page ([[places#The tree]]). The square mark at the start of a row is the handle: it is dragged with a pointer, and is a key that takes focus and moves the row with the arrow keys. It is built from the existing tokens, with the same pressed-key feel as the other controls, and shows a grip glyph (a small grid of dots) so that it reads as something to drag. The build is the reference for the note under a refused name and the look of a row being dragged.
- The places and the steps of a task ([[places#Tasks and places]], [[product#Steps of a task]]) have no mockup; the build is the reference. The mockups still show a single "Place" field, no "Steps" field, no "2/5" on a row and no "Tasks" list on the page of a place. All are made of existing components.
- The items of a task ([[places#Tasks that need an item]]) have no mockup; the build is the reference. The editor's "Items" field, the item choice with its "Chosen" tag, the "Running low" and "Expiring soon" tags on a task's items, and the "Tasks" panel of an item's page are made of existing components only, so the component sheet did not change. Task rows carry no sign for items.
- The "Delete account" panel of Me, the "Make owner" key of House with its dialog, and the lines about the page of connection instructions in the Agents panel have no mockup; the build is the reference. All are made of existing components.
- The line of a demo server, the notes where a `public` demo switches an action off, and the demo sign-in panel ([[product#Demo servers]]) have no mockup; the build is the reference.
- The note of a recommended update, the note of a part that needs a newer server, and the screen of a server too old for the app ([[product#Live updates]]) have no mockup; the build is the reference.
- The screen of an app too old for its server ([[product#Live updates]]) has no mockup; the build is the reference. The component sheet shows no full-screen state, so the screen is not on it.
- Dates in the mockups are English, day first ("Sun 29 Nov"); the app arranges dates per language. Translated labels are longer than English ones: a layout must hold French and Spanish text at 320px without clipping.
- The decorative pointers around the sign-in and setup prompt are drawn in CSS in the mockup and painted by Flutter in the app. The prompt text uses Silkscreen, and the [[translations|catalogue font test]] checks the text against both pixel-font weights and the display font.
- Now and the task editor are built for all three kinds of task ([[product#One-off tasks on Now]], [[product#Tasks that repeat after completion]], [[product#Tasks that repeat on the calendar, and auto-discard]]). The editor's [[product#Done before|Done before]] panel has the mockup's date and member chip and adds a plain line when the history is empty. The [[product#Starting from the last time it was done|Last done]] choice uses the existing date field and note styles under When. Now has its [[product#Filters|filters]]; an empty state switches to its filtered words only when the filter is what emptied the list. Keys carry no count, and a long member or room name is cut to one line. The keys of Who stay on one line and scroll sideways like those of Room, at every width, also with a mouse wheel or by dragging with a mouse; the edge fades where more keys wait, so the panel's height never depends on how many members or rooms there are; the Room group is absent while the household has no room. The editor's panels are numbered 01 What, 02 When, 03 If the day passes, 04 Who and where, 05 Done before and 06 for task lifecycle actions. The third is hidden for a one-off task with no date (owner's decision, 2026-12-07).
- The [[product#Next dates in the editor|next-dates preview]] uses the mockup's short weekday tags and cyan highlight for today. A localized label for today accompanies the highlight, capitalised ("Today"). While the rule is incomplete the box keeps its place and holds the fill-in hint, and a refusal stays in the box until the next answer arrives; both looks are on the component sheet.
