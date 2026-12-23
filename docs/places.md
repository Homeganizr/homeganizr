# Places and items

Status: Planned, nothing is built. This document holds the behaviour decided on 2026-12-22 for the next large feature. The mockups come first, then the slices in [[#Order of work]]. Until the first slice lands, rooms work as [[product#Rooms]] says.

The household describes its home as a tree of places and says where each thing is. A member can then answer "where is the drill?" from a phone.

Owner's decisions of 2026-12-22 unless marked otherwise. A point marked "orchestrator's decision" is open to the owner's correction.

## Vocabulary

| Term | Meaning |
|---|---|
| Place | A named spot in the home that can hold things and other places: a room, a cupboard, a shelf, a box. |
| Home | The top of the tree. Each household has exactly one. |
| Room | A place directly under Home. The word keeps its meaning from [[product#Vocabulary]]. |
| Item | A thing the household owns, kept in one place. |
| Path | The places from Home down to a place or an item: "Home > Garage > Left cupboard > Top shelf". |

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

- **One tree for the household.** Home exists from the start. It can be renamed, and it cannot be moved or deleted.
- **Rooms join the tree.** The rooms a household already has become the places directly under Home, in the same order, with the same names. Nothing about their tasks changes at that moment.
- **Depth.** A path has at most 10 places, Home included. Adding or moving a place that would go deeper is refused with a plain note.
- **Name.** The rules of a room's name ([[product#Rooms]]): 1 to 40 characters, the same cleaning, and two places inside the same place cannot have the same name, ignoring case. Two places in different parts of the tree may share a name ("Top shelf").
- **Order.** The places inside a place have the household's order, changed by dragging or from the keyboard, as rooms are today.
- **Moving a place** to another place takes everything inside it along: its places and its items. A move into itself, or into a place inside itself, is refused.
- **Deleting a place** asks for confirmation and names it. What it held moves up one level, to the place that contained it, and the confirmation says so (orchestrator's decision: nothing is lost silently, as a removed room leaves its tasks in place). A place moved up that would meet a place of the same name there is refused with a plain note; the member renames one first. Deletion follows [[product#Principles|"Deletion is final in the app"]].
- **How many.** Up to 2,000 places in a household (orchestrator's decision: a ceiling nobody should meet).
- **Any member** can manage places and items, as any member manages tasks and rooms.

### Tasks and places

- A task may be given to a place, as it is given to a room today. This stays optional ([[product#Principles]]).
- The room filter ([[product#Filters]]) keeps one key for each room. A room's key shows the tasks of that room and of every place inside it (orchestrator's decision).
- Deleting a place moves its tasks up one level, like its items. Deleting a room leaves its tasks without a place, as today.
- Choosing a place deeper than a room in the task editor arrives with its own slice ([[#Order of work]]). Until then the editor offers the rooms.

## Items

- **An item has** a name, one place, and optionally notes, a quantity, a minimum quantity, an expiry date and a picture.
- **Name.** 1 to 120 characters, cleaned like a task title ([[product#The editor, for a one-off task]]). Two items may have the same name, even in the same place.
- **Place.** An item is always somewhere. Home itself is a valid place for it ("somewhere in the house").
- **Moving** an item changes its place. Nothing else about it changes.
- **Quantity** is optional. When given it is a whole number from 0 to 9,999 (orchestrator's decision: no unit in the first version; "Flour 1 kg" goes in the name). A list row has "+" and "−" keys, so counting needs no form.
- **Expiry date** is optional. It is a day, read in the household's time zone.
- **Deleting** an item asks for confirmation and follows [[product#Principles|"Deletion is final in the app"]].
- **How many.** Up to 20,000 items in a household (orchestrator's decision).
- **How fast.** About 60 changes a minute for a member, as for tasks and rooms.

## Finding an item

- A search field looks in item names and place names.
- It ignores case and accents, and it accepts a small typing mistake.
- Each result shows the full path. Choosing a result opens the place with the item marked.

## Expiring soon

- A list of the items whose expiry date is in the next 7 days or has passed, nearest first (orchestrator's decision on the 7 days).
- It is in the app only. There is no email and no notification ([[product#Out of scope for v1]]).
- **No blame.** A passed date is a fact about the item. The list never says who added or placed it, and counts nothing about people ([[product#Principles]]).

## Running low

- An item can have a minimum quantity ("keep at least 2").
- When its quantity is less than the minimum, the item is on the "Running low" list, with its path.
- The list is read only. It is not the shopping list that [[product#Out of scope for v1]] plans for later.

## Pictures

- Home, each place and each item can have one picture.
- A member takes it with the phone's camera or chooses a file. JPEG, PNG and WebP are accepted, up to 10 MB (orchestrator's decision).
- The server makes its own copy at a reduced size, with a small version for lists. It removes what the camera wrote into the file, the location included. Nothing of the original file is kept.
- Only members of the household can see a picture. Its address cannot be guessed and does not work signed out.
- Replacing or removing a picture erases its file (orchestrator's decision: a picture of a home is private, so it is not kept after the member removes it).
- **Storage is a setting of the installation**: a folder on disk by default, or an S3-compatible object store. The operator's side goes in [[deployment]] when the slice is built.

## Labels with a code

- Each place has a "Print label" page: a QR code, the place's name and its path.
- Scanning the code with a phone opens that place in the app, after sign-in if needed.
- The code holds the app's address and an identifier of the place, nothing readable. The app draws it on the device; no outside service sees it.

## Live, and agents

- Every change to places and items shows on the open screens of the household without a reload ([[product#Live updates]]).
- **Agent tools are never optional** (owner's rule, 2026-12-22). Every slice below ships the MCP tools of its operations in the same pull request, as [[product#Agent access]] says: read the tree, search, the two lists, and add, edit, move and delete places and items, quantities and pictures included. A slice without its tools is not done.
- **The room tools are replaced** (owner's decision, 2026-12-22). The "Rooms" group of [[product#On House]] goes away with the first slice: one group, "Things", takes its place in the household's switches and in a token's tools, and the tools for places do what the room tools did.
- **Nothing is deployed yet** (owner, 2026-12-22), so a slice may change contracts, tools and stored data freely. No slice has to keep an old tool name or an old token working.
- How an agent sends a picture file is decided when the pictures slice is designed.

## Screens

Owner's decisions of 2026-12-22, from the mockups in `design/mockups/arcade/` ([[design-brief#Mockups]]):

- **The screen is called "Things".** It is a fifth entry in the menu, after All tasks: before House in the computer's rail, before the Add key in the phone's bar ([[design-brief#Chosen direction: arcade]]).
- **Home's screen is the Things screen itself**: the tree, Find, the keys to the two lists, and Home's own items and picture (orchestrator's decision).
- **The "Rooms" panel leaves House.** Rooms are managed on Things only.
- **Choosing a place** (to move an item or a place, and later in the task editor) goes one level at a time: the path on top, the places of that level below, a search, and one "Move here" key.
- **"Expiring soon" and "Running low" share one page**, and removing a picture asks for confirmation (orchestrator's decisions).

Phone and computer layouts carry equal weight, as everywhere ([[design-brief]]).

## Order of work

Each line is one vertical slice with its own pull request ([[workflow]]). Each slice includes its agent tools ([[#Live, and agents]]).

| Order | Slice | What a member can do after it |
|---|---|---|
| 1 | Places | See the home as a tree, with the rooms under Home; add, rename, order, move and delete places. |
| 2 | Items | Add an item to a place, edit it, move it, delete it; set a quantity and an expiry date. |
| 3 | Find | Search for an item or a place and see its path. |
| 4 | Expiring soon and running low | Read the two lists. |
| 5 | Tasks at any place | Give a task to a place deeper than a room. |
| 6 | Labels | Print a label for a place and open the place by scanning it. |
| 7 | Pictures | Add a picture to Home, a place or an item. Storage on disk or in an object store. |

## Ideas kept for later

Not decided, not planned:

- "Lent to" as a place of its own, so a lent item is not lost.
- Adding several items at once from a pasted list.
- Scanning a product's barcode to name an item.
- Categories or tags.
- A unit for the quantity.
- More than one home in a household.
