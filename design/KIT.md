# Nivo launcher

Quiet, responsive, familiar. Measurements use a 1710 × 1107 point display with 34 points of menu bar clearance, a hidden Dock and 2× backing scale. The grid responds to usable space. Native Settings and menus follow the system appearance.

## Grid and type

| Part | Standard size | Behavior |
| --- | --- | --- |
| Home | 7 columns by 5 rows, 189 × 170 point pitch | First icon centered at 286.5 × 178.5. Switch pages by swiping, clicking dots or using the keyboard. |
| Artwork | 98 point face | Mac app icons, live Clock and Calendar, or a 3 by 3 folder preview. The visible face includes the original artwork and preserves transparent edges. Full-size tiles and folder miniatures request separate representations at the display scale. |
| Label | System semibold, 13 points | White, centered 70 points below the icon center. Selected titles use the system accent. |
| Search | 280 × 36 point capsule centered at y 81 | Centered system magnifying glass and 15 point label at rest. Type to search, click to focus, Escape to clear. |
| Settings | 36 point target | A single trailing system gear. The launcher stays unbranded. The menu bar keeps the grid icon. |
| Pages | 8 point circles at 20 point intervals | White for active, 22% white for inactive, at y 987 on the reference display. Dots also accept app drops. |
| Folder | 556 × 566 point glass panel with three rows of three | The 52 point bold title sits above the leading edge. Dots are 29 points above the bottom. Click the title to rename or outside to return. |

## Motion and contrast

The grid starts at 105% and settles as it fades in over about 180 ms. Dismissal expands and fades for about 250 ms. Folder contents grow from the preview position, leaving the home grid in place behind the blur. Slow four-finger motion sets the grid scale and opacity directly. Releasing a short gesture returns to the starting position. A flick completes immediately. The fly-in and haptic switches are independent. Folder contents and the blurred home grid animate together over about 310 ms on opening and 255 ms on return. The heading fades independently. A page dot jumps directly to its page, while a swipe follows finger movement.

Live blur uses an active macOS visual effect behind the window, so both the visible desktop and other windows can contribute. Reduce Motion overrides transitions. Reduce Transparency supplies an opaque background and opaque controls.

Icons come from the local Mac and SF Symbols. Nivo retains its own icon, name, settings, shortcuts and custom folder data. No reference application assets are bundled.
