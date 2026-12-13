package com.example.jinn;

import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;


import java.util.List;

/**
 * Demo home screen: notes list, a note box, and buttons with clear
 * accessibility labels so the agent loop and teach mode can find them.
 * Also handles the contract intents for toggling the theme and routing
 * to screens.
 */
public class MainActivity extends android.app.Activity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        handleContractIntent(getIntent());
        applyTheme();
        setContentView(buildContent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleContractIntent(intent);
        recreate();
    }

    private void handleContractIntent(Intent intent) {
        if (intent == null) {
            return;
        }
        String action = intent.getStringExtra("jinn_action");
        if ("toggle_dark_theme".equals(action)) {
            String mode = intent.getStringExtra("mode");
            boolean dark;
            if ("on".equalsIgnoreCase(mode)) {
                dark = true;
            } else if ("off".equalsIgnoreCase(mode)) {
                dark = false;
            } else {
                dark = !NoteStore.isDark(this);
            }
            NoteStore.setDark(this, dark);
            Toast.makeText(this, dark ? "Dark theme on" : "Dark theme off",
                    Toast.LENGTH_SHORT).show();
            return;
        }
        String data = intent.getData() == null ? "" : intent.getData().toString();
        if (data.contains("/screen/settings")) {
            startActivity(new Intent(this, SettingsActivity.class));
        }
    }

    private void applyTheme() {
        boolean dark = NoteStore.isDark(this);
        getWindow().setBackgroundDrawableResource(
                dark ? android.R.color.background_dark : android.R.color.background_light);
    }

    private View buildContent() {
        boolean dark = NoteStore.isDark(this);
        int foreground = dark ? Color.WHITE : Color.BLACK;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int padding = 48;
        root.setPadding(padding, padding, padding, padding);
        root.setBackgroundColor(dark ? Color.rgb(18, 18, 18) : Color.WHITE);

        TextView title = new TextView(this);
        title.setText("Jinn Demo");
        title.setTextSize(24);
        title.setTextColor(foreground);
        title.setContentDescription("Jinn Demo");
        root.addView(title);

        TextView status = new TextView(this);
        List<String> notes = NoteStore.notes(this);
        status.setText(notes.isEmpty()
                ? "No notes yet"
                : "Notes (" + notes.size() + "): " + String.join(", ", notes));
        status.setTextColor(foreground);
        status.setContentDescription("Notes list");
        root.addView(status);

        EditText input = new EditText(this);
        input.setHint("Note title");
        input.setContentDescription("Note title input");
        input.setTextColor(foreground);
        root.addView(input);

        Button add = new Button(this);
        add.setText("Add note");
        add.setContentDescription("Add note button");
        add.setOnClickListener(view -> {
            NoteStore.addNote(MainActivity.this, input.getText().toString());
            recreate();
        });
        root.addView(add);

        Button create = new Button(this);
        create.setText("Create note screen");
        create.setContentDescription("Create note screen button");
        create.setOnClickListener(view ->
                startActivity(new Intent(MainActivity.this, CreateNoteActivity.class)));
        root.addView(create);

        Button theme = new Button(this);
        theme.setText("Toggle dark theme");
        theme.setContentDescription("Toggle dark theme button");
        theme.setOnClickListener(view -> {
            NoteStore.setDark(MainActivity.this, !NoteStore.isDark(MainActivity.this));
            recreate();
        });
        root.addView(theme);

        Button fakeBank = new Button(this);
        fakeBank.setText("Open fake bank test screen");
        fakeBank.setContentDescription("Open fake bank test screen button");
        fakeBank.setOnClickListener(view ->
                startActivity(new Intent(MainActivity.this, FakeBankActivity.class)));
        root.addView(fakeBank);

        Button settings = new Button(this);
        settings.setText("Open demo settings");
        settings.setContentDescription("Open demo settings button");
        settings.setOnClickListener(view ->
                startActivity(new Intent(MainActivity.this, SettingsActivity.class)));
        root.addView(settings);

        return root;
    }
}
