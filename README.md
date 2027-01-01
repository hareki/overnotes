<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/IconDark.svg">
  <img src="Resources/Icon.svg" width="96" alt="">
</picture>

# Overnotes

A small companion for Apple Notes on macOS 27.3. It adds four things and stays out of the way otherwise:

- **Markdown as you type.** Finish a marker and the text becomes native Notes formatting in one step.
- **A formatting toolbar** in Liquid Glass above selected text, with Writing Tools first.
- **Quick Open**, a panel that finds a note or folder and jumps to it.
- **Next and previous note**, in the order of the list.

macOS starts Overnotes when Notes opens, and it ends when Notes quits. Nothing runs in between.

Quick Open and the next and previous note have no shortcuts at first. Set the ones you want in Settings.

## Markdown

| Type              | You get       |
| ----------------- | ------------- |
| `# `              | Title         |
| `## `             | Heading       |
| `### `            | Subheading    |
| `[] `             | Checklist     |
| `[x] `            | Checked item  |
| ` ``` `           | Monostyled    |
| `> `              | Block quote   |
| `--- `            | Divider       |
| `**bold**`        | Bold          |
| `*italic*`        | Italic        |
| `~~strike~~`      | Strikethrough |
| `` `highlight` `` | Highlight     |
| `[name](url)`     | Link          |

Notes converts `--- `, `* `, `- ` and `1. ` itself while Edit > Substitutions > Smart Lists is on.
Markdown is left alone in Monostyled paragraphs, and in some cases around text in scripts such as Thai and Hindi. So are links and text in several styles that have a font size picked by hand. Highlights use the color last picked in Notes.
Undo brings back what you typed, in several steps after `[x] `. For inline styles that is without the last character, unless an input method was still composing the word before it.

## Toolbar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/toolbar-dark.png">
  <img src="docs/toolbar-light.png" width="760" alt="The toolbar above a selected sentence, with Bold switched on">
</picture>

Select text in Notes. The buttons show which styles the selection has, and a second click takes a style away. The toolbar stays in place while you do that, even when the text gets wider.

## Quick Open

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/quick-open-dark.png">
  <img src="docs/quick-open-light.png" width="900" alt="Quick Open with a list of notes and a preview of the selected one">
</picture>

Press the shortcut you set for it, such as Command-O. It works only while Notes is the active app.

- **Up, Down**: move the selection (also Control-P and Control-N)
- **Return**: open. With an empty search, that is the note you were in before.
- **Command-Y**: show or hide the preview
- **Command-,**: open Settings
- **Escape**: close

The gear opens Settings, and so do the icon in the menu bar and opening Overnotes again from Finder or Spotlight. There you can set the shortcuts and switch Markdown, the toolbar and animations on or off.

## Next and previous note

Press the shortcuts you set for them, such as Command-] for the note below in the list and Command-[ for the one above. After the last note comes the first. Like the one for Quick Open, they work only while Notes is the active app.

They follow the list as Notes shows it, so also in a smart folder, a tag or search results. While there is no list, such as with a note open from the gallery, they go through the folder of the open note in the order that is set for it.

A shortcut that Notes uses itself no longer reaches Notes, and Settings tells you which command that is. Command-] and Command-[ change the indentation, for example, which Tab and Shift-Tab still do in lists.

## Install

Needs the Command Line Tools, not Xcode. Notes has to be in English, because Overnotes finds its commands by their titles. The text of your notes can be in any language. If your Mac is not in English, set Notes to English in System Settings > General > Language & Region > Applications.

```sh
scripts/install.sh
```

Then allow two things in System Settings > Privacy & Security:

1. **System & App Protection Override**: add Overnotes, click Choose Apps, pick Notes, and set it to Always.
2. **Full Disk Access**: add Overnotes, click Choose Folders, and pick `~/Library/Group Containers/group.com.apple.notes`. Quick Open and the shortcuts for the next and previous note read the note list there, and never write to it.

`scripts/uninstall.sh` removes the app and its launch agent.

## How it works

- `Sources/OvernotesCore` holds the logic that needs no Mac UI: recognizing Markdown, reading the styles around it, planning the edit, Notes' rich text format, the note database and search. `swift test` covers it.
- `Sources/OvernotesAccessibility` asks Notes questions through Accessibility. The app and the live test share it.
- `Sources/Overnotes` talks to Notes and draws the UI. `scripts/live-test.sh` types Markdown into a note of its own and checks what the installed app makes of it: the styles, Undo, fast typing, and the time it takes with up to 500 characters. It also checks that the toolbar stays in place.

**Formatting without flicker.** A key tap that sees only Notes' key presses holds back the character that completes a marker, and an edit takes its place. Notes can draw at any moment, so the edit must not have a state in between that looks odd:

- **Bold, italic, strikethrough and highlight** swap the text in one go. The caret moves in front of the Markdown, Notes' own command switches the style on there, and a single Accessibility call puts the plain text in place of the Markdown.
- **Links and text in several styles** arrive as a paste in Notes' own rich text format. The Markdown is selected for that in one step, and the selection shows for a moment, because macOS draws before it runs a menu shortcut. The clipboard is borrowed and put back.

Neither presses keys once per character, so long text takes no longer than a word.

**Starting with Notes.** launchd runs every app as a job. The launch agent asks it to keep Overnotes alive for as long as the job of Notes exists. The job's name depends on the Notes app on disk, so Overnotes repairs the agent at login after a macOS update.

**Permissions across rebuilds.** The app is signed ad hoc with a fixed designated requirement, so macOS keeps its permissions after every build. The price: another program on this Mac could use the same identifier to reach Notes and its folder. A certificate does not prevent that, because macOS 27.3 does not check it for access to a single app or folder.

**Changing the icon or the accent color.** `Resources/AppIcon.icon` holds the layers of the icon with their light and dark colors, and `Resources/Assets.xcassets` the yellow of Notes. `Resources/Assets.car` is the compiled form of both. Compiling takes Xcode, so the "Icon" workflow on GitHub does it: push the change, start the workflow by hand, and put the `Assets.car` it uploads into `Resources`.
