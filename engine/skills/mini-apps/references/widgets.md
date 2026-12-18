# Home-screen widgets

A widget shows part of a Mini App on the home screen: today's numbers, the next thing to do, a button that ticks something off. It is one file of the app's, written in JSX, and it reads and writes the same `fishpocket.storage` as the page. It is not a page: no React, no hooks, no DOM, no CSS, no scrolling. iOS draws a few still pictures ahead of time from what your code returns, and runs your code again when there is a reason to.

Read this file whole before writing one. What a widget may be written with is fixed: only what is listed here exists. `~/apps/habits` and `~/apps/days` each have one that shares its data code with the page (their `widgets/` and `data.js`).

## Contents

- app.json: naming the widget, its `sizes`, `refresh`
- The file: an example, and its four exports (`load`, `actions`, `redrawAt`, the picture)
- Elements: every element and prop, fonts, colours
- Sizes: the room each size has, what each is for, what shows before anything is saved
- Taps: `Link` and `Button`
- With the page: one set of data
- Limits
- Check it and look at it
- Changing one that is on the home screen

## app.json

```json
{
  "name": "喝水", "icon": "💧", "color": "#32ADE6", "description": "记下今天喝了多少水",
  "sdk": "1.3",
  "widgets": {
    "today": { "api": 1, "name": "今天喝水", "file": "widgets/today.jsx", "sizes": ["small", "medium"] }
  }
}
```

- The key (`today`): lower-case letters, digits, hyphens. **Never change it, nor the app's id, once the user has it**: a widget on the home screen is found by them, and one whose key is gone only says so.
- `api`: `1`. `name`: what the user picks it by, short, in their language (or `{"zh-Hans": …, "en": …}`). `file`: `.jsx`, `.tsx`, `.js` or `.ts` in the app's folder.
- `sizes`: the ones you have a layout for, of `small` (2 × 2 icons), `medium` (4 × 2), `large` (4 × 4) and `extraLarge` (4 wide × 6 high, upright, from iOS 27). All four are for iPhone, iPhone Duo and iPad alike; `extraLarge` is not the old wide one only an iPad had. Each is optional, and one is enough. Make those that suit what the widget shows and what the user asked for, and say in your answer which there are. iOS still lets the user place every size: one you did not list is drawn with the next smaller layout you have, given its real width and height. That keeps it working; it is not a design for that size.
- `refresh`: minutes between looks for fresh data, 15 or more. Only for data from the network. Leave it out otherwise: the widget already follows the app's own data, its buttons, and the date.

An app may have several widgets. An app imported from a file runs none until it is made the user's own.

## The file

```jsx
import { VStack, HStack, ZStack, Text, Icon, ProgressView, Button } from 'fishpocket/widget'

const day = (ms) => new Date(ms).toLocaleDateString('sv-SE')   // 2026-12-18

// What the picture needs, from storage or the network.
export async function load() {
  return {
    goal: (await fishpocket.storage.get('goal')) ?? 2000,
    cups: (await fishpocket.storage.get('cups')) ?? {},
  }
}

// What the buttons do: change the data. The widget is drawn again after each.
export const actions = {
  async drink({ args, now }) {
    const cups = (await fishpocket.storage.get('cups')) ?? {}
    await fishpocket.storage.set('cups', { ...cups, [day(now)]: (cups[day(now)] ?? 0) + args.ml })
  },
}

// The picture.
export default function Widget({ data, now, size }) {
  const drunk = data.cups[day(now)] ?? 0
  const ring = (
    <ZStack>
      <ProgressView style="circular" value={drunk} total={data.goal} color="cyan" lineWidth={9} />
      <Text font={22} weight="bold">{drunk}</Text>
    </ZStack>
  )
  const add = (
    <Button action="drink" args={{ ml: 250 }}>
      <HStack spacing={3} width="fill" height={32} background="quaternary" cornerRadius={16}>
        <Icon name="plus" font="caption" weight="bold" />
        <Text font="footnote" weight="semibold">250</Text>
      </HStack>
    </Button>
  )
  if (size.name === 'small') return <VStack spacing={10}>{ring}{add}</VStack>
  return (
    <HStack spacing={20}>
      {ring}
      <VStack alignment="leading" width="fill">
        <Text font="headline">{drunk >= data.goal ? '今天喝够了' : `还差 ${data.goal - drunk} 毫升`}</Text>
        {add}
      </VStack>
    </HStack>
  )
}
```

Four exports, nothing else. Each takes one object. The file runs from the top every time: what you keep in a variable is gone the next time. It may import the app's own `.js`, `.jsx`, `.ts`, `.tsx` and `.json` files by relative path (share the date and counting code with the page), never a package or a URL.

- **`load({ now })`**, async, optional. Returns what the picture needs, as JSON (128 KB at most: pick and add up here, do not return everything). It runs when the widget is placed, when the app's data changes, after a button, at `refresh`, after the last planned redraw. It may run more often than you think, so running twice must do no harm. Without `load`, `data` is `null`.
- **`actions`**, optional: `async name({ args, now })`. Change the data with `fishpocket.storage` and return nothing. Read the value again before changing it; do not write back the `data` the picture had. The picture may be old when it is tapped, so say in `args` what should be, `{ id, done: true }`, not "toggle".
- **`redrawAt({ data, now })`**, optional, not async: the later times (ms or `Date`) at which the same data looks different: a meeting starts, "in 3 hours" becomes "in 2". Midnight is always redrawn, so "today" and days left need nothing. At most 60 are drawn ahead. iOS may be minutes late; for something that ticks use `Timer`.
- **the default export, `Widget({ data, now, size })`**: returns one element, not async, no storage and no network. It is called ahead of time for each later moment, so take the time from `now` (ms). `new Date()` and `Date.now()` give that moment too. `size` is `{ name, width, height }`: what you have to fill, margins already taken off.

In `load` and actions: `fishpocket.storage` (`get`, `set`, `remove`, `keys`), `fetch` (any `https` address, no cross-origin rules, text in and out), timers. Nothing else of `fishpocket`. `console` goes to `~/apps/<id>/.widget.log`, and so do errors. `navigator.language` is the phone's language, as on the page, so both can share one file of wording.

Catch a failed `fetch` yourself: keep the last good answer in storage, return it, and show when it is from. When `load` throws, the widget goes on with the data it had; if it never had any it shows a note.

Text an agent writes (a digest, advice) is not made in a widget: have the page, a background script or a schedule ask you, save the answer in storage, and show it.

## Elements

All from `'fishpocket/widget'`. Text goes in `<Text>` only. `null`, `undefined` and `false` children and props count as not there. Your own components work (functions taking props); so do fragments, arrays and `map`.

| Element | Its own props (default) |
| --- | --- |
| `VStack` | `spacing` (8), `alignment` (`center`) |
| `HStack` | `spacing` (8), `alignment` (`center`; also `firstTextBaseline`, for a big number with a small unit) |
| `ZStack` | `alignment` (`center`); the last child is in front |
| `Spacer` | none: takes the room left over in a stack |
| `Divider` | none: a hairline across the stack |
| `Text` | `font` (`body`), `weight` (`regular`), `color` (`primary`), `lineLimit` (**1**), `minimumScaleFactor` (1; down to 0.5), `alignment` (`leading`) |
| `Timer` | `date` (required), `countsDown` (true), `font`, `weight`, `color`, `minimumScaleFactor`, `alignment` as `Text`. Ticks by itself: `4:59`, `1:04:59` |
| `Icon` | `name` (an SF Symbol that iOS 17 has, required), `font`, `weight`, `color` |
| `Image` | `src` (a picture file in the app's folder, by its path from there, or a `data:` URL, required), `contentMode` (`fill`, or `fit`), `width` (`fill`), `height` (`fill`) |
| `Rectangle` | `color` (`primary`), `width` (`fill`), `height` (`fill`) |
| `Circle` | `color` (`primary`), `width` (`fill`), `height` (`fill`) |
| `ProgressView` | `value` (required), `total` (1), `style` (`linear`, or `circular`), `color` (`blue`), `trackColor` (`quaternary`), `lineWidth` (6), `width` (`fill`) |
| `LineChart` | `values` (up to 400 numbers spaced evenly, first at the left, `null` for a gap, required), `min`, `max` (the box's bottom and top; default the lowest and highest value), `color` (`blue`), `fillColor` (none; the area under the line), `lineWidth` (2), `width` (`fill`), `height` (`fill`) |
| `Button` | `action` (a name in `actions`, required), `args` (`{}`, small JSON). Holds one element |
| `Link` | `to` (`#/place` in the app's page, or `https://…`, required). Holds one element |

`VStack`, `HStack`, `ZStack`, `Text`, `Timer` and `Icon` also take:

- `padding`: points, or `{ horizontal, vertical }`.
- `width`, `height`: `fit` (the default), `fill`, or points, padding included.
- `background`, `cornerRadius`, `border` (`{ color, width }`), `opacity`.

`Image` and `Rectangle` take `cornerRadius`, `border` and `opacity`; `Circle` takes `border` and `opacity`; `ProgressView` and `LineChart` take `opacity`. `Button`, `Link`, `Spacer` and `Divider` take none: style the element inside.

The order is fixed, whatever order you write: padding, size, background, corners, border, opacity. There are no shadows, gradients, margins, percentages, grids, axes, animations or scrolling. A grid is rows of `HStack`; a curve is a `LineChart`, its labels `Text` beside it; a bar chart is `Rectangle`s with a `height` you work out.

- `alignment` is one of `topLeading`, `top`, `topTrailing`, `leading`, `center`, `trailing`, `bottomLeading`, `bottom`, `bottomTrailing`: how a stack's children line up, and where the content sits when the box is larger. So a widget that starts at the top left is `<VStack alignment="topLeading">`.
- Room in a row or column: points and `fit` first, the rest shared equally by `fill`, what is left to `Spacer`. A name of unknown length beside a value: `<Text width="fill">{name}</Text><Text>{value}</Text>`.
- The outermost element always fills the widget, and its `background` is the widget's, edge to edge. The app keeps a margin of 16 around everything: add no padding of your own there.

**`font`**: a style, which grows with the user's text size as far as it fits, or points (8 to 120), which stay: use points for big numbers and for text inside a ring. `largeTitle` 34, `title` 28, `title2` 22, `title3` 20, `headline` 17 semibold, `body` 17, `callout` 16, `subheadline` 15, `footnote` 13, `caption` 12, `caption2` 11. `weight`: `regular`, `medium`, `semibold`, `bold`. A line is about 1.2 times the size high; a Chinese character about as wide as the size.

**Colours**: a name, `#RRGGBB`, `#RRGGBBAA`, or a pair `{ light: '#8A3FC7', dark: '#C98BF5' }`. Names: `primary`, `secondary`, `tertiary` for text, `quaternary` for grey boxes and tracks, `white`, `black`, `clear`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`. A widget is seen in light and in dark: with a background of your own, give it as a pair, and text on it as a name or a pair. The user can also tint the whole home screen, where colours go and only how solid things are is left: never tell two things apart by colour alone.

## Sizes

`size.width` × `size.height`, margins off:

| | usual | smallest | largest |
| --- | --- | --- | --- |
| `small` | 126 × 126 | 104 × 104 | 158 × 158 |
| `medium` | 306 × 126 | 268 × 104 | 380 × 158 |
| `large` | 306 × 322 | 268 × 268 | 380 × 394 |
| `extraLarge` | 306 × 518 | 268 × 432 | 380 × 630 |

- What each is for. Small: one number or one thing, and at most one button. Medium: two parts side by side, or three rows. Large: a list or a grid. Extra large: what large has, and a second part worth the room, such as the month above today's list. Each size you make gets its own layout for its own amount of content: do not stretch one over another, and leave a size out when there is nothing more to put in it.
- The smallest above is an iPad's, the largest an open iPhone Duo's. An iPad also has a wide size, about 596 × 268, drawn with your `large`: let rows and columns `fill` the width.
- Work out how many rows fit from `size.height`, never a fixed count: `data.items.slice(0, Math.floor((size.height - 16) / 32))`.
- It is glanced at from arm's length. One thing large, the rest small and quiet. The label under it says only Fish Pocket, so a small title helps where it is not plain what it shows.
- Draw "everything done" and "none left" as well.

**Nothing is saved the first time it is seen, and it must look like itself already.** The user meets it in the chat and on the home screen before ever opening the page. Keep the data the page starts with in the file both share (`read(null)` returns it), and let `load` and the actions begin from it too: the rows are there and can be tapped at once. When only the user can know the data (a weight, a name), draw the same layout with a dash, zeros and empty tracks, and link it to where it is entered. Never a line telling them to open the app first.

## Taps

- Anywhere: opens the app's page.
- `<Link to="#/item/3">…</Link>` opens the page with `location.hash` set to `#/item/3`; on a page that is open already, `hashchange` fires. Write the page so that it goes there: read `location.hash` when it starts, and listen to `hashchange`. With the whole widget going to one place, make `Link` the outermost element.
- `<Button>` runs its action without opening the app. Give what is in it a box of at least 28 × 28, better 44: `<Icon name="circle" width={28} height={28} />`.
- No `Button` or `Link` inside another.

## With the page

One set of data, under the same keys. The page saves, and the widget follows; a button in the widget changes something, and an open page hears `fishpocket.storage.onChange`. Use that in the page to show it. Each key is read and written whole, and the later write wins.

Keep what the widget reads small (512 KB at most in one run, storage and network together). An app with years of entries keeps a short summary under a key of its own for the widget, written whenever the page saves.

A photo of the user's: the page draws it small on a canvas (600 points at most) and stores it as a `data:` URL.

## Limits

200 elements in a picture, 32 inside one another. 1000 characters in a `Text`. `args` of 1 KB. Pictures of 4 MB together once decoded, over all the moments drawn ahead. `load` or an action: 10 seconds, the network included. Code that runs on for 2 seconds without a pause is stopped, and that widget stays off until its code changes.

## Check it and look at it

1. `mini-app check <id>` runs every widget on a copy of the user's data, at every size you list and at the later times it asks for, and taps every button. Fix what it reports.
2. Then look: `browser open fishapp://<id>/__fishapp/widgets`, then `browser screenshot --full-page true --out /tmp/widgets.png`, and read that picture once. It shows every widget at every size you list, light and dark, drawn by the app itself, and lists what has too little room, there or on the smallest screen. A long name that ends in … is fine; a label or a number that does is not. It draws the copy of the data the app's page has in your browser: to see it with something in it, open `fishapp://<id>/`, save some there (`browser evaluate 'return fishpocket.storage.set("cups", {"2026-12-18": 5})'`), and open the widgets again.

Mend what is broken, cut or unreadable. What could only be a little prettier, leave: the user is waiting for it, sees it in the chat as soon as you answer, and will say what to change.

When the user says a widget shows an error, read `~/apps/<id>/.widget.log`.

The app's card under your reply shows the widget at work, and its button 添加到主屏幕 (Add to Home Screen) the steps to place it: point the user to it, and do not write the steps out. You cannot place it for them.

## Changing one that is on the home screen

It follows your new code when your turn ends. Keep its key, and keep reading data saved in the old shape. Change `name`, the look and the sizes freely.
