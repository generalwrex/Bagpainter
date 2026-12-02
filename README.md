<p align="center"><img src="docs/logo.png" width="160" alt="Bag Painter logo"></p>

# Bag Painter

A World of Warcraft **Forever** addon. You paint where things go, right on your actual bags and bank, and that's where they live from then on. Looting, sorting, the game's Clean Up Bags: it all ends up back in your painted spots.

Already have your bags set up the way you like? Hit **Learn my bags** and it paints them as they are. Nothing moves.

* [CurseForge](https://www.curseforge.com/wow/addons/bagpainter)
* [Report a bug](https://github.com/generalwrex/Bagpainter/issues)
* [Changelog](CHANGELOG.md)

## Install

1. Grab it from CurseForge (or download this repo and rename the folder to `Bagpainter`).
2. Put it in `World of Warcraft\_forever_\Interface\AddOns\Bagpainter`.
3. Log in. A short setup asks how you want your bags, then offers a tour.

## Getting started

Open your bags and type `/bp` (or click the tab beside your bag window, or the minimap button). A small panel shows up. Pick an area, then click or drag over your bag slots.

Don't want to paint anything? Pick one of these from the **Learn my bags** menu:

| Choice | What it does |
| --- | --- |
| Keep them how they are | Each kind of item gets an area where it already sits. Single items get pinned. |
| Every item stays in its exact slot | Pins every item where it is now. |
| Just the basics | Consumables and quest items up front, gray junk at the end. |
| Crafter | The basics plus a mats block at the back, one area per profession with Tradekeeper. |
| Gatherer | The basics plus herbs, ore and stone, leather and cloth blocks. |
| Adventurer | Potions, food, bandages and oils up front, a gear block, junk at the end. |

Learning also makes the first empty slots, where new loot lands, your gray junk area: loot shows up there and Tidy takes what isn't junk to its own spot (a setting). Your bank gets learned the next time you open it. Changed your mind? `/bp learn undo`. Want to start fresh? **Clear all** on the Advanced panel (or right-click any area) deletes every area.

## What you can paint

* **Areas by type**: cloth, leather, metal, herbs, cooking and enchanting mats, elemental, parts, potions, food, bandages, oils, scrolls, quest items, gear, recipes, keys, gray junk
* **Profession mats**: an area for a profession's mats (with Tradekeeper)
* **Your own lists**: an area for exactly the items you pick
* **Pins**: one item in one exact slot, always. In Move mode, wherever you drop something gets pinned there
* **Keep clear**: an empty area keeps those slots free for loot
* **Keep-out lists**: keep a specific item out of an area
* **A-Z**: keep an area in name order
* **To vendor / To destroy**: drop junk in, and at a vendor Bag Painter lists it and sells on click. Destroying always asks first
* **Guild bank**: the GM and officers can paint the guild bank and push the layout to the guild

## Simple or Advanced

* **Simple**: your areas, Learn my bags, Tidy and Done. That's it.
* **Advanced**: a bigger panel in sections: brushes (slot, row, column, whole bag, pin, move), Paint/Delete modes, the grid, vendor list, any color (its own color picker), per-area switches and every option.

Switch anytime in `/bp options`.

## Works with your bags

* **The game's bags** (combined or one at a time) and **Bagnon**: you paint right on the real slots, bank and bank bags too, plus the reagent bag.
* **BetterBags** and other self-sorting bag addons: they decide where things show up, so there's no slot to paint. Bag Painter gives each of your areas a category instead.
* **[Tradekeeper](https://www.curseforge.com/wow/addons/tradekeeper)**: sorts your crafting mats at the bank and puts them where you painted.

## Commands

| Command | What it does |
| --- | --- |
| `/bp` | Start or stop painting your bags |
| `/bp learn` | Paint your bags the way they're sorted now (`exact`, `replace`, `bags`, `undo`) |
| `/bp preset <name>` | A ready-made layout: `basics`, `crafter`, `gatherer`, `adventurer` |
| `/bp tidy` | Put everything in its painted spot |
| `/bp layout` | The grid: our own bag to paint on, even with your bags closed |
| `/bp vendor` | What's in your To vendor / To destroy areas |
| `/bp guild` | The guild bank layout (GM: `lock`, `unlock`, `push`, `reset`) |
| `/bp tour` | A short tour of the painting panel |
| `/bp setup` | The first-time setup again |
| `/bp options` | Settings |
| `/bp bug` | Copy-paste info for a bug report |
| `/bp help` | Every command |

Key bindings (Key Bindings > AddOns > Bag Painter): paint, the grid, Tidy, the vendor list.

## Tidying

Bag Painter tidies by itself after looting, when you open your bags, at the bank and after Clean Up Bags. Each one can be turned off in `/bp options`. It moves one item at a time, so it never fights the game.

## For addon authors

`_G.Bagpainter` (see [Core/Api.lua](Core/Api.lua)) lets other addons ask where an item should go (`LayoutDest`), whether a slot is its home (`AtHome`, `HasHome`), run one rearranging step inside their own mover (`RearrangeStep`), tell Bag Painter to wait while they move things (`SetBusy`), and open the painter. `SetHooks` hands it profession info so areas can hold a profession's mats.

## Found a bug?

Type `/bp bug` in game and paste it into an [issue](https://github.com/generalwrex/Bagpainter/issues). Thanks!

## License

MIT. See [LICENSE](LICENSE).
