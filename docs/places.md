# Places and items

Status: Built. Members describe their home as a tree of places on the Things screen, keep items in places, find them, read the "Expiring soon" and "Running low" lists, give a task one or several places, print a label with a code for a place, and add a picture to Home, a place or an item. Agents have a tool for every operation except fetching a picture.

The household describes its home as a tree of places and says where each thing is. A member can then answer "where is the drill?" from a phone.

Owner's decisions of 2026-12-22 unless marked otherwise. A point marked "orchestrator's decision" is open to the owner's correction. Nothing was deployed when this was built, so no old route, tool or event was kept.

## Vocabulary

| Term | Meaning |
|---|---|
| Place | A named spot in the home that can hold things and other places: a room, a cupboard, a shelf, a box. |
| Home | The top of the tree. There is exactly one. |
| Room | A place directly under Home. The word keeps its meaning from [[product#Vocabulary]]. |
| Item | A thing the household owns, kept in one place. |
| Path | The places from Home down to a place or an item: "Home › Garage › Left cupboard › Top shelf". |

## The tree

```mermaid
flowchart TD
    Home --> Kitchen
    Home --> Garage
    Garage --> Cupboard[Left cupboard]
    Cupboard --> Shelf[Top shelf]
    Shelf --> Drill([Drill])
    Kitchen --> Flour([Flour])
    Home --> Tent([Tent])
```

Boxes are places, rounded boxes are items.

- **One tree for the household.** Home exists from the start. Home is named in the language the household is set up in ("Home", "Maison", "Casa"). It can be renamed from its own page, and it cannot be moved or deleted.
- **Rooms are places.** The places directly under Home are the rooms. A place moved deeper stops being a room; a place moved under Home becomes one.
- **Depth.** A path has at most 10 places, Home included. Adding or moving a place that would go deeper is refused with a plain note, and "Add inside" is not offered at the tenth level.
- **Name.** 1 to 40 characters, with the same rule for characters as a task's title ([[product#The editor, for a one-off task]]): at least one visible character, nothing invisible or control, every kind of space stored as one ordinary space. Two places inside the same place cannot have the same name, ignoring case ("Écurie" and "Ecurie" are two names). Two places in different parts of the tree may share a name ("Top shelf").
- **Order.** The places inside a place have the household's order, changed by dragging a handle or with the arrow keys from the same handle. A new place and a moved place go last.
- **Moving a place** to another place takes everything inside it along: its places and its items. A move into itself, or into a place inside itself, is refused. A move to where it already is does nothing.
- **Deleting a place** asks for confirmation and names it. The places inside it take its spot one level up, in their order; its items move up one level too; the dialog says so. If a place that moves up would meet a place of the same name there, the delete is refused before the dialog, with a plain note; the member renames one first. Deletion follows [[product#Principles|"Deletion is final in the app"]]: the row is kept, marked.
- **How many.** Up to 2,000 places in a household, Home included (orchestrator's decision: a ceiling nobody should meet).
- **How fast.** A member can make about 60 changes a minute to places and items together; beyond that a change is refused for a moment with a plain note. Reordering with a held key and a run of count presses each go out as one change.
- **Any member** can manage places and items, as any member manages tasks.

### Tasks and places

- A task may be given up to 10 places, each any place except Home (owner's decision, 2026-12-27). This stays optional ([[product#Principles]]); a task with no place is ordinary. A place and a place inside it can both be on one task. The task stays one task: it is done once, for all its places.
- In the task editor the field is "Places". A key opens the [[#Choosing a place|place choice]] and adds one place; each chosen place has a key that takes it off. Home cannot be chosen, and a place already on the task carries a "Chosen" tag.
- A task row shows its places by their own names, without the path, so that it fits a phone (orchestrator's decision). Up to three places are named; with more, the row names two and "+N", and a screen reader hears the others. Two places with the same name look alike on a row; the editor shows the path.
- The page of a place has a "Tasks" list with the tasks that are exactly at that place, the running ones, then the paused ones. Home has none. A task opened from there returns there.
- The room filter ([[product#Filters]]) keeps one key for each room. A room's key shows a task when at least one of its places is that room or inside it, so a task at places of two rooms shows under both keys.
- Deleting a place moves its tasks up one level, like its items. Deleting a room takes that room off its tasks, which keep their other places. A place deleted while someone edits a task leaves the list in their editor.
- A place deleted by someone else while the editor is open falls back, visibly, to "No place".
- An edit that says nothing about the place keeps it. This matters to agents: see [[scheduling#Tasks and occurrences]].

## Items

- **An item has** a name, one place, and optionally notes, a quantity, a minimum quantity and an expiry date.
- **Name.** 1 to 120 characters, cleaned like a task title. Two items may have the same name, even in the same place.
- **Notes.** Plain text, up to 2,000 characters.
- **Place.** An item is always somewhere. Home itself is a valid place for it ("somewhere in the house"); Home's items show on the Things screen.
- **Moving** an item changes its place with the [[#Choosing a place|place choice]]. Editing an item never moves it.
- **Quantity** is optional. When given it is a whole number from 0 to 9,999, with no unit ("Flour 1 kg" goes in the name). A row has "+" and "−" keys, so counting needs no form. An item without a quantity has no keys.
- **Counting.** A run of presses is sent as one change, 0.7 seconds after the last press. Two members counting at the same time both count. The keys stop at 0 and 9,999. What is pending is sent when the member leaves the screen, hides or closes the window, or signs out. Signing out waits at most 3 seconds for it; if a count may not have been saved, the sign-in screen says so, naming no item and no person.
- **Expiry date** is optional. It is a day, read in the household's time zone.
- **A place's list of items** is ordered by name, ignoring case and accents, 200 at a time with "Show more".
- **Deleting** an item asks for confirmation and follows [[product#Principles|"Deletion is final in the app"]].
- **How many.** Up to 20,000 items in a household (orchestrator's decision).

## Finding an item

- The Find field on the Things screen looks in item names and place names. It does not look in notes.
- It ignores case and accents, and the order of the words. Every word typed must match: a whole word, the start of a word, or the inside of one.
- It forgives one typing mistake: a wrong, missing, extra or swapped letter, or a left-out space between two words. The typed word must have four letters or more to match a whole word this way, and five or more to match the start of a longer word.
- Each result shows the full path. Choosing an item opens its place with the item marked; choosing a place opens it.
- At most 50 results, the closest first, with a plain line when there are more.
- The search is in the address (`?q=`), so a reload keeps it.

## Expiring soon

- A list of the items whose expiry date is in the next 7 days or has passed, nearest first (orchestrator's decision on the 7 days). "Today" is the household's day, and an open list follows when the day turns.
- A date is said plainly: "Expires 28 Dec", "Expires today, 23 Dec", "Expired 3 Dec".
- It is in the app only. There is no email. On a phone or a tablet, a member can turn on a notification that comes when something new enters a list ([[product#Notifications]]).
- **No blame.** A passed date is a fact about the item. The list never says who added or placed it, and counts nothing about people ([[product#Principles]]).

## Running low

- An item can have a minimum quantity ("keep at least 2").
- When its quantity is less than the minimum, the item is on the "Running low" list, with its path, quantity and minimum. An item with no quantity is never low.
- The "+" and "−" keys work on the list, and an item leaves it when it is no longer low.
- It is not the shopping list that [[product#Out of scope for v1]] plans for later.

The two lists share one page with two tabs, opened from the Things screen. Each shows at most 200 items and says so when there are more.

## Tasks that need an item

A task can name the items it needs (owner's decision, 2026-12-25): "AC filters" on "Change AC filters". What the editor shows is in [[product#The editor, for a one-off task]].

- **Several, both ways.** A task names up to 20 items; an item can be named by any number of tasks. Naming none is ordinary.
- **The items belong to the task**, not to one occurrence: every occurrence shows the same items.
- **Nothing happens to an item when a task is done.** Completing, discarding or undoing never changes a quantity, and asks nothing. The link only shows things.
- **On a task**, each item shows its name, its path, how many are left, and its "Running low" or "Expiring soon" mark. Tapping it opens the item; Back returns to the task.
- **Task rows show no sign of items** (orchestrator's decision). Some rows have no second line, so a sign would make them taller on a phone.
- **On an item's page**, a "Tasks" panel lists the tasks that name it: the running ones in the order of All tasks, then the paused ones by title. Each opens the task. Ended and deleted tasks are left out, and no date that has passed is shown ([[product#Principles]]). The panel lists at most 100 tasks, with a plain line when there are more.
- **Deleting an item** takes it off its tasks; the tasks stay. Deleting a task removes its links. The dialog for deleting an item does not say that tasks lose it.
- **Any member** can set the items of a task.

Known limits, left as they are: opening an item from the editor drops unsaved text without asking, as every other way out of the editor does; going from a task to an item, then to another task, and cancelling there loses the way back to the first task.

## Labels with a code

- Each place page, Home's included, has a "Print label" key. It opens a page with a QR code, the place's name and its path.
- Printing gives one label, 62 mm wide, with nothing else on the paper (orchestrator's decision on the size).
- In the phone app, a "Scan a label" key opens the camera; a label of another server, or a code that is no label, gets one plain line and opens nothing ([[product#The app on a phone or a tablet]]). The code is read on the device, without an outside service.
- Scanning the code with the phone's own camera opens that place in the web app; "Scan a label" in the phone app opens it there. Someone signed out signs in first and then lands on the place. A place that is gone shows the plain "not here any more" state.
- The code holds the app's address and the place's identifier, nothing readable. The app draws it on the device; no outside service sees it.
- Sign-in only ever returns to an address of the app itself.

## Pictures

- Home, each place and each item can have one picture. It shows on the place's page and the item's form, and small on item rows, on item results in Find and in the two lists. A place's picture shows on its page only.
- A member takes it with the phone's camera or chooses a file; on a touch screen these are two keys. A new item can hold its picture before it is first saved.
- JPEG, PNG and WebP are accepted, judged by what the file contains and not by its name, up to 10 MB. Anything else is refused with a plain note that names the three formats; a phone's HEIC photo is among the refused, and phones usually convert when a web page asks for a picture. An animated WebP is refused; an animated PNG keeps its still frame.
- **The server makes its own copies**: a picture of 1,600 px at most on its long side and a small one of 320 px, both JPEG. Everything the camera wrote into the file is gone, the location included. Transparent parts become white. Nothing of the original file is kept.
- Only members of the household can see a picture. Its address does not work signed out or by guessing.
- **Removing** asks for confirmation. Replacing or removing a picture erases its files, and so does deleting its place or item (orchestrator's decision: a picture of a home is private, so it is not kept after the member removes it). The files go within about a minute.
- **How many.** One per place and per item, 5,000 per household as shipped, and about 10 uploads a minute per member. Each refusal is a plain note.
- **Signing out while a picture is being sent** waits for it, for at most 3 seconds together with any counts. A picture not finished by then is stopped and nothing of it is stored; the sign-in screen says "A picture may not have been saved.", naming no place, no item and no person. Leaving or closing the page during a send asks for confirmation where the browser allows it; a send cannot outlive its page ([[product#Joining and signing in|Staying signed in]]).
- **A picture refused by something in front of the server**, such as a proxy with a lower size limit, gets the line "The server did not accept a picture this large." and no retry, since a retry cannot succeed ([[deployment#The reverse proxy]]).
- **Agents** can set and remove a picture, and see that there is one. A picture sent by an agent is at most 750,000 bytes, as base64, because a larger limit would apply to every call on the agent endpoint. An agent cannot download a picture.
- **Storage is a setting of the installation**: a folder on disk by default, or an S3-compatible object store. The operator's side is in [[deployment#Pictures]]; how it is built is in [[architecture#Pictures]].

## Choosing a place

One component serves moving an item, moving a place and the task editor (owner's decision: one level at a time).

- The path is on top, as keys that go back up. Below are the places of the current level. A search looks in all places and shows each result with its path. One key confirms; Escape empties the search first, then closes.
- It opens where the thing is: the item's place, the parent of the place being moved, or, for a task, beside the place chosen last.
- A move that cannot be made says why in the same sheet: into itself, too deep, or a name already there.
- If the level shown is deleted by someone else, it falls back to the nearest place that is left.

## Choosing an item

The task editor's "Items" field adds an item through a picker that reuses the search and the place browsing of the Things screen. It opens at the task's first place, or at Home when the task has none. It adds one item at a time. An item already on the task carries a "Chosen" tag. Each result shows the item's name and path, since two items may have the same name.

## Screens

Owner's decisions of 2026-12-22, from the mockups in `design/mockups/arcade/` ([[design-brief#Mockups of places and items]]):

- **The screen is called "Things"** ("Objets", "Cosas"). It is a fifth entry in the menu, after All tasks: before House in the computer's rail, last in the phone's bar ([[design-brief#Chosen direction: arcade]]).
- **Home's screen is the Things screen itself**: the tree, Find, the keys to the two lists, and Home's own items (orchestrator's decision). The tree opens folded (owner's decision, 2026-12-25): only Home and the rooms show. A branch the member opens stays open until sign-out or a reload of the page. Adding a place inside a folded branch opens the way to it for the member who added it, and for nobody else; moving a place into a folded branch does not open it. The mockup (`things.html`) still opens two branches; the build is the reference.
- **The "Rooms" panel left House.** Rooms are managed on Things only.
- A place has its own page: its items, the places inside it, and the keys to rename, move, delete and print a label.

| Address | Screen |
|---|---|
| `/things` | The tree, Find, Home's items |
| `/things/:placeId` | A place; `?mark=` an item marks it |
| `/things/items/:itemId` | An item's form; `new` for a new one |
| `/things/lists` | "Expiring soon"; `?tab=low` for "Running low" |
| `/things/:placeId/label` | The label |
| `/things/scan` | Scan a label (phone app only) |

Phone and computer layouts carry equal weight, as everywhere ([[design-brief]]).

## Live, and agents

- Every change to places and items shows on the open screens of the household without a reload ([[live-updates#Real-time events]]): `places.changed` and `items.changed`.
- **Agent tools are never optional** (owner's rule, 2026-12-22). Every operation shipped its MCP tool in the same pull request, and the same holds for what comes next. The one exception is fetching a picture's file: no tool returns a file ([[mcp#Files from an agent]]).
- **The room tools were replaced.** One group, "Things", holds the twenty tools below in the household's switches and in a token's tools ([[product#On House]]). A household that had switched room tools off keeps the matching place tools off.
- An agent gives a task its places through the task tools, with `place_ids`, and reads them as `places` ([[scheduling#The places of a task]]). It builds a label's address from `list_places`: the app's address, then `/things/` and the place's identifier.
- An agent sets the items of a task through the task tools, with `item_ids`, and reads them as `items`. `get_item` returns the tasks that name the item, as `tasks` (at most 100) and `more_tasks`. It brings tasks up to date first, so it can answer 503 `unavailable`. See [[scheduling#The items of a task]].
- A change to a task's items sends `tasks.changed`, which makes an open item read again. A change to an item or a place makes an open task read again ([[live-updates#Real-time events]]).

| Tool | Operation | Changes something |
|---|---|---|
| `list_places` | `GET /api/v1/places` | no |
| `create_place` | `POST /api/v1/places` | yes |
| `rename_place` | `PATCH /api/v1/places/{placeId}` | yes |
| `move_place` | `PUT /api/v1/places/{placeId}/parent` | yes |
| `reorder_places` | `PUT /api/v1/places/{placeId}/order` | yes |
| `delete_place` | `DELETE /api/v1/places/{placeId}` | yes |
| `list_items` | `GET /api/v1/places/{placeId}/items` | no |
| `get_item` | `GET /api/v1/items/{itemId}` | no |
| `create_item` | `POST /api/v1/items` | yes |
| `update_item` | `PATCH /api/v1/items/{itemId}` | yes |
| `move_item` | `PUT /api/v1/items/{itemId}/place` | yes |
| `change_item_quantity` | `POST /api/v1/items/{itemId}/quantity-changes` | yes |
| `delete_item` | `DELETE /api/v1/items/{itemId}` | yes |
| `search_things` | `GET /api/v1/search?q=` | no |
| `list_expiring_items` | `GET /api/v1/expiring-items` | no |
| `list_low_items` | `GET /api/v1/low-items` | no |
| `set_place_picture`, `remove_place_picture` | `PUT`, `DELETE /api/v1/places/{placeId}/picture` | yes |
| `set_item_picture`, `remove_item_picture` | `PUT`, `DELETE /api/v1/items/{itemId}/picture` | yes |

`update_item` changes only the fields it is sent; `no_quantity`, `no_minimum` and `no_expiry` clear one, and empty notes remove the notes.

## How it is built

The tables, triggers and lock order are in [[tenancy#Places and items]]. The browser's side is in [[frontend#Places and items]].

### Refusals

| Code | Meaning |
|---|---|
| `invalid_name` | The name is empty, too long, or has a character that is not allowed |
| `parent_not_found`, `place_not_found`, `item_not_found` | Unknown or deleted. For a task, Home is refused as `place_not_found` too. `item_not_found` also answers a task that names an unknown or deleted item |
| `place_name_taken` | A place with that name is already there |
| `moved_up_name_taken` | Deleting would bring a place next to one of the same name |
| `place_too_deep` | The path would be longer than 10 |
| `place_inside_itself` | A move into itself or into a place inside itself |
| `home_is_fixed` | Home cannot be moved or deleted |
| `too_many_places`, `too_many_items` | The household's ceiling is reached |
| `too_many_task_items` | A task was given more than 20 items |
| `places_changed` | A reorder was made from a list that is no longer current |
| `invalid_notes`, `invalid_expiry`, `invalid_quantity_change` | The value is refused; a year before 1900 is not an expiry |
| `no_quantity`, `quantity_out_of_range` | A count on an item without a quantity, or past 0 or 9,999 |
| `unavailable` | Places, items or the search are busy; try again |
| `too_many_requests` | The rate limit, with how long to wait |

### Limits

| Limit | Value | Setting |
|---|---|---|
| Changes to places and items, per member | 60 a minute, bursts of 20 | `HOMEGANIZR_PLACES_WRITE_RATE_PER_MINUTE`, `HOMEGANIZR_PLACES_WRITE_BURST` |
| Searches, per member | 120 a minute, bursts of 30 | none |
| Searches at once | 1 for the server, with up to 10 waiting; a waiting search gives up after 2 seconds | none |
| Search text | 120 characters; 8 words of 40 letters are used | none |

### Search

Names are matched in the server process, over the current places and items read in one snapshot (orchestrator's decision, from the reviews). The reason given by the authors and accepted in review: short words match badly with trigrams. With at most 22,000 names the cost is bounded, and the limits above bound how many searches run at once. The search folds names when it runs and stores nothing, so its rules can change without a migration. `name_key` serves two other things: the order of a list of items, and the uniqueness of a place's name among its neighbours.

### Going back

The places, items and pictures are in the first migration; the items of a task are in the second. A released migration is never changed. See [[deployment]] and [[architecture#Stack]].

## Ideas kept for later

Not decided, not planned:

- "Lent to" as a place of its own, so a lent item is not lost.
- Adding several items at once from a pasted list.
- Scanning a product's barcode to name an item.
- Categories or tags.
- A unit for the quantity.
- More than one home in a household.
- Several labels on one sheet.
