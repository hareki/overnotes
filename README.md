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

| Type            | You get           |
| --------------- | ----------------- |
| `# `            | Title             |
| `## `           | Heading           |
| `### `          | Subheading        |
| `[] `           | Checklist         |
| `[x] `          | Checked item      |
| ` ``` `         | Monostyled        |
| `> `            | Block quote       |
| `--- `          | Divider           |
| `**bold**`      | Bold              |
| `*italic*`      | Italic            |
| `~~strike~~`    | Strikethrough     |
| `==highlight==` | Highlight         |
| `[name](url)`   | Link              |

Notes converts `--- `, `* `, `- ` and `1. ` itself while Edit > Substitutions > Smart Lists is on.
Markdown is left alone in Monostyled paragraphs. Highlights use the color last picked in Notes.
Undo brings back what you typed.

## Quick Open

Press Command-O in Notes. The shortcut works only while Notes is the active app.

- **Up, Down**: move the selection (also Control-P and Control-N)
- **Return**: open. With an empty search, that is the note you were in before.
- **Command-Y**: show or hide the preview
- **Escape**: close

The gear opens Settings, and so does opening Overnotes again from Finder or Spotlight. There you can change the shortcut and switch Markdown, the toolbar and animations on or off.

## Install

Needs the Command Line Tools, not Xcode.

```sh
scripts/certificate.sh  # once
scripts/install.sh
```

macOS asks for your password whenever a build is signed. Click **Allow**, not **Always Allow**: with Always Allow, any program could sign itself as Overnotes without you noticing.

Then allow two things in System Settings > Privacy & Security:

1. **System & App Protection Override**: add Overnotes, click Choose Apps, pick Notes, and set it to Always.
2. **Full Disk Access**: add Overnotes, click Choose Folders, and pick `~/Library/Group Containers/group.com.apple.notes`. Quick Open reads the note list there and never writes to it.

`scripts/uninstall.sh` removes the app and its launch agent.

## How it works

- `Sources/OvernotesCore` holds the logic that needs no Mac UI: recognizing Markdown, planning the edit, Notes' rich text format, the note database and search. `swift test` covers it.
- `Sources/Overnotes` talks to Notes and draws the UI.

**Formatting without flicker.** A key tap that sees only Notes' key presses holds back the character that completes a marker. In its place it sends the whole edit as one batch of key presses. Notes works through queued events before it draws again, so the steps in between never show. Inline styles arrive as a single paste in Notes' own rich text format; the clipboard is borrowed for that moment and put back.

**Starting with Notes.** launchd runs every app as a job. The launch agent asks it to keep Overnotes alive for as long as the job of Notes exists. The job's name depends on the Notes app on disk, so Overnotes repairs the agent at login after a macOS update.

**Permissions across rebuilds.** `scripts/certificate.sh` puts a self-signed certificate in the login keychain, and every build is signed with it. macOS ties the permissions to that certificate, so they survive rebuilds, and no other program can claim them.
