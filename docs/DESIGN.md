# Deck: how it looks and moves

Approved by the user on 2026-12-14 (the "dense" page and the states below).
Minimal and monochrome: **colour comes from the app icons and from two dots**.
The status dot is green while connected. The dot of the app in use has the
accent, which the user picks (indigo at first). Nothing else is coloured: no red,
no gradients, no shadows, no background picture. When in doubt, leave it out.

The code for all of this is in `packages/deck_ui`. Do not repeat its numbers
elsewhere: use `DeckColors`, `DeckGrid`, `DeckMotion`, `KeyFace`.

## Page

- Blocks: `big` (one button, 2 x 2 cells), `wide` (2 x 1), `panel` (rows of four
  small buttons on one surface).
- `DeckGrid.arrange` places them, for any list of blocks, without holes, in both
  orientations. A page is full at 8 rows upright (`DeckGrid.rowsOf`).
- 8 px between blocks and around the page, radius 24. The page fills the screen.
- The strip with the page names, the Mac's status and the theme switch shares
  its space with the camera cutout: on top upright (about 42 px), on the left
  sideways (about 36 px, text turned to read upwards).
- Font Figtree, 500. Names 13 in panels, 16 in wide, 20 in big, 14 in the strip.

## At rest, only two marks

1. **The highlight** (`raised`, 5 px inside the spot, radius 19) is behind the
   app in use on the Mac. There is one per page, drawn between the surfaces and
   the buttons, above every block. It *travels* to the next app, changing size
   on the way (380 ms, spring). It follows the Mac too, for example on Cmd+Tab.
   When the app in front has no button it fades out.
2. **The dot** says that an app is open, like in the Dock. Muted, except on the
   app in use, where it has the accent.

Everything else appears for a moment and goes away.

## States of a button

| State | What happens |
| --- | --- |
| Pressed | On touch down, without waiting for the Mac: `raised` behind it, contents scale to 0.96 in 80 ms, short haptic tick. Springs back on release. |
| Done, action | The glyph turns into a check that draws itself (240 ms), back after 780 ms. |
| Done, app | No check. The highlight arriving is the answer. |
| Last used, action | The `raised` trace stays, then fades by itself (1.8 s in all). Never permanent: it would compete with the highlight. |
| Waiting | Only after 200 ms without an answer: the picture breathes (opacity 1 to .35, 620 ms each way). |
| Opening a closed app | Breathes until the Mac says that it is in front (`DeckActivity`), not until the ack, which comes sooner. Then dot and highlight. Gives up quietly after 10 s. |
| Failed | Sideways shake (340 ms), double haptic, the name is replaced by the reason for 2 s ("Not allowed"). The strip shows what to do about it for 4 s. |
| Icon not here yet | An empty tile in the shape of an icon, barely visible, then a fade to the icon. Names do not move. |

## States of the connection

| State | What happens |
| --- | --- |
| Connecting, first seconds | The cached page is there at .28 opacity, without highlight or dots. Status dot breathes. |
| Connected | Buttons light up from top to bottom (560 ms in all), once. Solid green status dot, then the Mac's name. |
| Lost | Same dimming after a 1.2 s grace, status dot becomes a ring, "Reconnecting". Touching a button shakes the status, not the button. |
| Bluetooth off, not allowed | Dimmed page. The strip says what to do. |
| No page yet | One sentence in the middle of the screen. |

## The screen

| State | What happens |
| --- | --- |
| Other page | Swipe, or tap its name. The name's tone changes. |
| Edit on the Mac | Blocks travel to their new place (420 ms), matched by id. New ones fade in, removed ones fade out. |
| Light or dark | Plain cross-fade (220 ms). Follows the system until the switch is used, then remembers the choice. |
| Idle | After 2 minutes without a touch, while connected: a black veil at .72 fades in (protects the OLED). The first touch wakes it *and* counts as a press. |

With the system's "remove animations" setting on: no travel, shake or scaling,
only fades. Meaning never depends on movement alone.

## Widgets

- A number as large as its place allows, a bar under it, the name at the bottom.
  The unit is .58 of the number's size and muted. Digits are tabular and never
  cross-fade.
- Positions depend on the size of the spot, not on the reading. Before the first
  one: an en dash and an empty bar.
- In a panel, names line up with those of apps and glyphs.
- Bars are ink on ink at .12. Anything above zero shows at least a dot.
- Sparklines go from 0 to 1, newest at the right. Big meters with a trend have
  one, wide ones only if there is room.
- A toggle that is on has an ink tile behind its glyph.
- Agent limits show what is *left*. Panel: the tightest. Wide: a segment per
  limit. Big: a labelled row per limit.
- Bars, sparklines and toggles ease for 260 ms, then nothing runs.

- (Proposed) In a panel, a widget can be 1 to 4 spots wide. From 2 it looks like in a wide
  block.

## Double tap (proposed)

The first tap is sent at once, never held back. A second one within 300 ms moves
the app to the next monitor, but only if it was in front before the first tap.

## Meetings and media (proposed)

A page named "Meeting" or "Media" appears after the user's own pages while there
is something to control. It never opens by itself. It uses ordinary blocks.

## The spot being edited, on the Mac

No outline. A tone of `ink` behind it comes and goes (1.1 s each way) for as long
as it is selected, and starts at its strongest after a click. Fainter while the
keyboard is in the inspector. It stays still, at its strongest, while another app
is in front and with animations removed.

## Hold and drag

- A hold of 380 ms lifts the button: `raised`, scale 1.06, the rest of the deck
  dims. Letting go leaves the monitor menu open, for apps when there are two or
  more monitors. Moving over 18 px closes the menu and starts a drag.
- The menu is a small plan of the desk: monitors where they really are. The
  scrim is `ground` at .62, the panel `surface` with radius 24.
- While dragging, big and wide buttons shrink to about 136 px so the page stays
  visible. The old place and empty places are outlined. A drop on a button swaps.
- 600 ms within 28 px of a side edge turns the page.
- The Mac decides. The button waits where it was dropped, then lands in 420 ms.
  If refused, or after 6 s of silence, it travels back and shakes.
- A tap on the Mac's name opens the accent panel. It stays open while choosing;
  the current colour has an ink ring.
- With animations removed, all of this only fades.

## Performance

120 Hz on the Xiaomi 13 is the target. Animate transforms, opacity and paint,
never layout. One button's animation must not repaint the page.
