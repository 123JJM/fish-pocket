# An app's icon

`icon.svg` in the app's folder takes the place of the emoji, and draws the app's mark on the tab bar when it is pinned. Keep `icon` and `color` in `app.json` all the same: they show until the icon is drawn, and wherever it cannot show. An older app may have an `icon.png`, which still works but has no tab bar mark: delete it when you draw the SVG.

It is one SVG that looks different in each place it shows, by CSS. The app draws it in a page whose `<html>` has classes: none for the icon itself, and `tab` for the tab bar's mark, with `selected` when its tab is the chosen one and `dark` on a dark bar. Write rules with them as ancestors: `.tab .bg { display: none }`, `.tab.selected .fruit { fill: #FF3B30 }`, `.tab.selected.dark .seed { fill: #fff }`.

- The icon: a square `viewBox`, a background over all of it, edge to edge with no rounded corners (the app rounds them), and a simple, bold picture of what the app is for, shown at about 60 to 120 points. No text and no photos.
- The tab mark: the same picture as a simple mark that reads at 28 points beside the app's own tabs: no background, no fine detail, about a twelfth of the box clear at the edges, strokes about 2 units wide in a 24-unit box. The tab bar colours it as it does its other marks (grey when not chosen, the app's ink when chosen, light or dark as the bar is): only its shape counts, and how opaque each part is.
- Say in `app.json` that it has one: `"tabIcon": "tint"`, and the tab bar colours it chosen or not; `"tabIcon": "color"`, and chosen it shows in the colours you draw for `.tab.selected` (give that a `.dark` look that reads on a dark bar too). Without `"tabIcon"` the tab bar shows the default Mini App mark.
- Nothing runs and nothing loads when it is drawn: no scripts, no links outside the file, at most 256 KB.
- Look at every one of them in your browser: `fishapp://<id>/__fishapp/icon`.

With `"tabIcon": "color"`, the chosen tab shows the fruit in red:

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <style>
    .bg { fill: #34C759 } .fruit { fill: #FF3B30 } .seed { fill: #1C1C1E }
    .tab .bg { display: none }
    .tab .fruit { fill: none; stroke: #000; stroke-width: 2 }
    .tab.selected .fruit { fill: #FF3B30; stroke: none }
    .tab.selected.dark .seed { fill: #FFFFFF }
  </style>
  <rect class="bg" width="24" height="24"/>
  <path class="fruit" d="M4 9a8 8 0 0 0 16 0z"/>
  <circle class="seed" cx="9" cy="12" r="1.2"/><circle class="seed" cx="15" cy="12" r="1.2"/>
</svg>
```

`mini-app pin <id>` puts the app on the tab bar with this mark: give the app an `icon.svg` and `"tabIcon"` before pinning one that has none.
