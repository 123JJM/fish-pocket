# An app's page

For writing or restyling the page of a Mini App: the layout rules of a phone, sound, and the check to run before handing it over.

## Lay it out for a phone

It runs on a phone, and the user cannot scroll it sideways: nothing may be wider than the screen. Write it for a narrow touch screen from the start, not a desktop page that is shrunk afterwards.

- Width: lay it out in %, `flex` and `grid` with `fr` columns, with `box-sizing: border-box` on everything. Never a fixed width or `min-width` above 360px. A part that may grow (a long name, a number with many digits, a URL) wraps (`overflow-wrap: anywhere`) or is cut with an ellipsis; a flex or grid child that holds text gets `min-width: 0`. Tables, a row of many chips, a wide chart: let only that part scroll sideways (`overflow-x: auto`), or stack it.
- Images, video and canvas: `max-width: 100%`. A game board or canvas is sized from the screen (`min(100%, …)`, the page's own width), not a fixed number of pixels.
- `index.html` needs `<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">` in its head, or the phone lays it out 980 wide and shrinks it. A component app (`App.jsx`) has one already.
- It fills the phone screen under a native title bar, which shows `name` and a close button. Do not draw your own title bar or close button.
- From iOS 26 that bar is see-through: the page starts below it and scrolls up beneath it, blurred there by the system. Lay the page out as if the bar were not there: `100dvh` is the height below the bar and `env(safe-area-inset-top)` is 0, so add no top padding for it. Give `html` or `body` a background colour; it shows behind the bar.
- Phones held upright are 360 to 430 points wide; an iPad shows it wider, so cap the content's width (`max-width`, centred) rather than stretching it. Touch targets at least 44 points. No hover-only controls.
- Use the system font (`-apple-system, system-ui`). Support dark mode with `@media (prefers-color-scheme: dark)` unless the app has its own fixed look.
- Respect the bottom safe area: `padding-bottom: env(safe-area-inset-bottom)` on fixed bottom bars.
- Avoid `position: fixed` layouts that break when the keyboard opens. Use `100dvh`, not `100vh`.
- Text in the user's language.
- `alert`, `confirm` and `prompt` work. A link to a web page opens in a browser sheet over the app.

The examples in `~/apps` show all of this in a real app, with their text in the phone's language (their `i18n.js`).

## Sound

Give a game sound effects, made with the Web Audio API rather than audio files. WebKit starts a page's audio only inside a tap, so create or resume the `AudioContext` in a tap handler before the first sound. Set `navigator.audioSession.type = 'ambient'` where it exists, so the sounds mix with the user's music and follow the silent switch, and give the user a way to turn them off. `fruit-flip`, `habits`, `days` and `what-to-eat` show it (their `sound.js`).

## Check that nothing runs off the side

After `mini-app check <id>` passes, with the app open in your browser (`browser open fishapp://<id>/`), take a screenshot and run:

```
browser evaluate 'const w = innerWidth; const clipped = (e) => { for (let p = e.parentElement; p && p !== document.body; p = p.parentElement) if (getComputedStyle(p).overflowX !== "visible") return true; return false; }; return {width: w, overflow: document.documentElement.scrollWidth > w, wide: [...document.querySelectorAll("body *")].filter((e) => e.getBoundingClientRect().right > w + 1 && !clipped(e)).slice(0, 5).map((e) => e.outerHTML.slice(0, 80))}'
```

`overflow: true`, or anything under `wide` (sticking out past the screen, not inside a part that scrolls or clips), is a bug: fix it and look again. When `width` is over 430 (your browser is on an iPad), this cannot see a phone's overflow: go through the CSS for the width rules above instead. Do it again on each screen the app has (a list with long entries, the empty state, a dialog).

Run-time errors are in the page's console. There `fishpocket.storage` works on a copy of the user's data, made again when the user's data changes, and `localStorage` belongs to the browser: what you click or save while testing does not reach the user.
