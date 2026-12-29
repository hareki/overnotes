<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/IconDark.svg">
  <img src="Resources/Icon.svg" width="96" alt="">
</picture>

# Overnotes

A small companion for Apple Notes on macOS 27.3. It adds three things and stays out of the way otherwise:

- **Markdown as you type.** Finish a marker and the text becomes native Notes formatting in one step.
- **A formatting toolbar** in Liquid Glass above selected text, with Writing Tools first.
- **Quick Open**, a panel that finds a note or folder and jumps to it.

macOS starts Overnotes when Notes opens, and it ends when Notes quits. Nothing runs in between.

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
Markdown is left alone in Monostyled paragraphs, and in some cases around text in scripts such as Thai and Hindi. Highlights use the color last picked in Notes.
Undo brings back what you typed. For inline styles that is without the last character, which never gets into the note.

## Toolbar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/toolbar-dark.png">
  <img src="docs/toolbar-light.png" width="760" alt="The toolbar above a selected sentence, with Bold switched on">
</picture>

Select text in Notes. The buttons show which styles the selection has, and a second click takes a style away.

## Quick Open

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/quick-open-dark.png">
  <img src="docs/quick-open-light.png" width="880" alt="Quick Open with a list of notes and a preview of the selected one">
</picture>

Press Command-O in Notes. The shortcut works only while Notes is the active app.

- **Up, Down**: move the selection (also Control-P and Control-N)
- **Return**: open. With an empty search, that is the note you were in before.
- **Command-Y**: show or hide the preview
- **Escape**: close

The gear opens Settings, and so do the icon in the menu bar and opening Overnotes again from Finder or Spotlight. There you can change the shortcut and switch Markdown, the toolbar and animations on or off.

## Install

Needs the Command Line Tools, not Xcode.

```sh
scripts/install.sh
```

Then allow two things in System Settings > Privacy & Security:

1. **System & App Protection Override**: add Overnotes, click Choose Apps, pick Notes, and set it to Always.
2. **Full Disk Access**: add Overnotes, click Choose Folders, and pick `~/Library/Group Containers/group.com.apple.notes`. Quick Open reads the note list there and never writes to it.

`scripts/uninstall.sh` removes the app and its launch agent.

## How it works

- `Sources/OvernotesCore` holds the logic that needs no Mac UI: recognizing Markdown, reading the styles around it, planning the edit, Notes' rich text format, the note database and search. `swift test` covers it.
- `Sources/OvernotesAccessibility` asks Notes questions through Accessibility. The app and the live test share it.
- `Sources/Overnotes` talks to Notes and draws the UI. `scripts/live-test.sh` types Markdown into a note of its own and checks what the installed app makes of it: the styles, Undo, fast typing, and the time it takes with up to 500 characters.

**Formatting without flicker.** A key tap that sees only Notes' key presses holds back the character that completes a marker, and an edit takes its place. Notes can draw at any moment, so the edit must not have a state in between that looks odd:

- **Bold, italic, strikethrough and highlight** swap the text in one go. The caret moves in front of the Markdown, Notes' own command switches the style on there, and a single Accessibility call puts the plain text in place of the Markdown.
- **Links and text in several styles** arrive as a paste in Notes' own rich text format. The Markdown is selected for that in one step, and the selection shows for a moment, because macOS draws before it runs a menu shortcut. The clipboard is borrowed and put back.

Neither presses keys once per character, so long text takes no longer than a word.

**Starting with Notes.** launchd runs every app as a job. The launch agent asks it to keep Overnotes alive for as long as the job of Notes exists. The job's name depends on the Notes app on disk, so Overnotes repairs the agent at login after a macOS update.

**Permissions across rebuilds.** The app is signed ad hoc with a fixed designated requirement, so macOS keeps its permissions after every build. The price: another program on this Mac could use the same identifier to reach Notes and its folder. A certificate does not prevent that, because macOS 27.3 does not check it for access to a single app or folder.

**Changing the icon or the accent color.** `Resources/AppIcon.icon` holds the layers of the icon with their light and dark colors, and `Resources/Assets.xcassets` the yellow of Notes. `Resources/Assets.car` is the compiled form of both. Compiling takes Xcode, so the "Icon" workflow on GitHub does it: push the change, start the workflow by hand, and put the `Assets.car` it uploads into `Resources`.
