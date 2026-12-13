# Jinn App Contract

A simple way for **your own apps** to tell Pocket Jinn what they can do,
so you can say things like:

- "Create a note titled Shopping in NotesApp"
- "Turn on dark theme in NotesApp"
- "What can you do in NotesApp?"

Pocket Jinn reads the declaration from the installed app itself. Nothing
is sent to the internet, and Pocket Jinn will only run actions whose
target activity is **exported**.

## 1. Declare the actions file in your manifest

Add this to your app's `AndroidManifest.xml` (on the `<application>`
element):

```xml
<meta-data
    android:name="jinn.actions"
    android:resource="@xml/jinn_actions" />
```

## 2. Write `res/xml/jinn_actions.xml`

```xml
<?xml version="1.0" encoding="utf-8"?>
<jinn-actions>

    <action
        id="create_note"
        title="Create a note"
        description="Creates a new note with the given title"
        descriptionHi="शीर्षक के साथ नया नोट बनाता है"
        risky="false">
        <parameter name="title" type="string" required="true"
            description="Title of the note" />
        <intent
            action="android.intent.action.VIEW"
            data="jinn://notes/create"
            targetClass=".CreateNoteActivity">
            <extra name="title" from="title" />
        </intent>
    </action>

    <action
        id="toggle_dark_theme"
        title="Toggle dark theme"
        description="Turns dark theme on or off"
        risky="false">
        <parameter name="mode" type="string" required="false"
            description="on, off, or empty to flip the current state" />
        <intent
            action="android.intent.action.VIEW"
            data="jinn://theme/toggle"
            targetClass=".MainActivity">
            <extra name="jinn_action" value="toggle_dark_theme" />
            <extra name="mode" from="mode" />
        </intent>
    </action>

</jinn-actions>
```

### Action attributes

| Attribute | Meaning |
| --- | --- |
| `id` | Stable machine name, like `create_note`. |
| `title` | Short human title, used in "What can you do in …?" answers. |
| `description` | Plain English: what happens when it runs. Write it for the user (and the on-device model). |
| `descriptionHi` | Optional Hindi description. |
| `risky` | `true` means Pocket Jinn asks the user to confirm before running. Use it for sending, deleting, paying or anything hard to undo. |

### Parameter attributes

| Attribute | Meaning |
| --- | --- |
| `name` | Parameter name, used in the data URI template and extras. |
| `type` | `string`, `int`, `long`, `bool` or `double`. |
| `required` | `true` (default) when the caller must supply it. Pocket Jinn asks for missing required parameters instead of guessing. |
| `description` | Plain-English explanation. |

### Intent attributes

| Attribute | Meaning |
| --- | --- |
| `action` | Intent action, for example `android.intent.action.VIEW`. |
| `data` | Data URI. `{param}` placeholders are replaced with the call's values (URL-encoded). |
| `targetPackage` | Package to target. Defaults to your own package. |
| `targetClass` | Activity class, fully qualified or relative (`.MainActivity`). Omit it to let Android resolve by action/data. |
| `type` | MIME type, when needed. |

### Extra attributes

| Attribute | Meaning |
| --- | --- |
| `name` | Extra key your activity reads with `getStringExtra(name)` etc. |
| `from` | Parameter name the value comes from. |
| `value` | Fixed literal value. Wins over `from` when present. |
| `type` | How to convert the value: `string`, `int`, `long`, `bool`, `double`. |

## 3. Handle the intent in your app

Your exported activity receives a normal explicit/view intent. Read the
extras, do the work, and finish (or show the result screen):

```kotlin
val title = intent.getStringExtra("title").orEmpty()
if (title.isNotBlank()) saveNote(title)
finish()
```

Keep the work honest: if a required extra is missing, show a short message
in your app instead of inventing data.

## 4. Security rules (please follow these)

1. **Protect exported entry points.** Declare a signature-level
   permission in your app and require it on the activities your contract
   targets:

   ```xml
   <permission
       android:name="com.Sarthak.pocket_jinn.permission.JINN_CONTROL"
       android:protectionLevel="signature" />

   <activity
       android:name=".CreateNoteActivity"
       android:exported="true"
       android:permission="com.Sarthak.pocket_jinn.permission.JINN_CONTROL">
       …
   </activity>
   ```

   `signature` means the permission is granted only to apps signed with
   the **same certificate** as your app. Pocket Jinn declares
   `<uses-permission>` for it, so it works when Pocket Jinn and your app
   are signed with the same key (for example the same debug keystore
   during development, or your release keystore for both). With a
   different key, Android refuses the start and Pocket Jinn reports that
   honestly instead of working around it.
2. **Mark risky things `risky="true"`** — sending messages, deleting,
   purchases, account changes. Pocket Jinn confirms with the user first.
3. **Treat every extra as untrusted text.** A voice assistant passes what
   the user said. Validate lengths and values in your app.
4. **Never ask for passwords or OTPs through contract actions.** Do not
   put secrets in extras.
5. Keep `description` honest: Pocket Jinn reads it aloud and may choose
   the action because of it.

## 5. A working example

`sample_app/` in this repository is a tiny app named **Jinn Demo** that
implements this contract with four actions (`create_note`, `list_notes`,
`toggle_dark_theme`, `open_screen`), the signature permission above, and
proper accessibility labels. Build it, install it next to Pocket Jinn,
and Pocket Jinn discovers its actions automatically within seconds — no
restart needed.
